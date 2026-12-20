#include "napi/native_api.h"

#include <cstdint>
#include <cstring>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

#include "smb_bridge.h"

namespace {

struct WorkBase {
  napi_env env = nullptr;
  napi_async_work work = nullptr;
  napi_deferred deferred = nullptr;
  SmbError error;
  bool ok = false;
};

struct NativeFileRef {
  std::shared_ptr<SmbSession> session;
  int64_t localId = 0;
};

std::mutex g_registryMutex;
std::map<int32_t, std::shared_ptr<SmbSession>> g_connections;
std::map<int32_t, NativeFileRef> g_files;
int32_t g_nextConnectionHandle = 1;
int32_t g_nextFileHandle = 1;

bool getStringArg(napi_env env, napi_value value, std::string& out) {
  napi_valuetype type = napi_undefined;
  if (napi_typeof(env, value, &type) != napi_ok || type != napi_string) {
    return false;
  }
  size_t length = 0;
  if (napi_get_value_string_utf8(env, value, nullptr, 0, &length) != napi_ok) {
    return false;
  }
  std::vector<char> buffer(length + 1, '\0');
  size_t copied = 0;
  if (napi_get_value_string_utf8(env, value, buffer.data(), buffer.size(), &copied) != napi_ok) {
    return false;
  }
  out.assign(buffer.data(), copied);
  return true;
}

bool getInt32Arg(napi_env env, napi_value value, int32_t& out) {
  napi_valuetype type = napi_undefined;
  if (napi_typeof(env, value, &type) != napi_ok || type != napi_number) {
    return false;
  }
  return napi_get_value_int32(env, value, &out) == napi_ok;
}

bool getInt64Arg(napi_env env, napi_value value, int64_t& out) {
  napi_valuetype type = napi_undefined;
  if (napi_typeof(env, value, &type) != napi_ok || type != napi_number) {
    return false;
  }
  return napi_get_value_int64(env, value, &out) == napi_ok;
}

bool getBoolArg(napi_env env, napi_value value, bool& out) {
  napi_valuetype type = napi_undefined;
  if (napi_typeof(env, value, &type) != napi_ok || type != napi_boolean) {
    return false;
  }
  bool result = false;
  if (napi_get_value_bool(env, value, &result) != napi_ok) {
    return false;
  }
  out = result;
  return true;
}

napi_value makeError(napi_env env, int32_t code, const std::string& message) {
  napi_value messageValue = nullptr;
  napi_create_string_utf8(env, message.c_str(), NAPI_AUTO_LENGTH, &messageValue);
  napi_value errorValue = nullptr;
  napi_create_error(env, nullptr, messageValue, &errorValue);
  napi_value codeValue = nullptr;
  napi_create_int32(env, code, &codeValue);
  napi_set_named_property(env, errorValue, "code", codeValue);
  return errorValue;
}

void throwError(napi_env env, int32_t code, const char* message) {
  napi_throw(env, makeError(env, code, message));
}

bool queueWork(napi_env env, napi_value* promiseOut, const char* name,
  napi_async_execute_callback execute, napi_async_complete_callback complete,
  WorkBase* context) {
  context->env = env;
  napi_value promise = nullptr;
  if (napi_create_promise(env, &context->deferred, &promise) != napi_ok) {
    return false;
  }
  napi_value resourceName = nullptr;
  if (napi_create_string_utf8(env, name, NAPI_AUTO_LENGTH, &resourceName) != napi_ok) {
    return false;
  }
  if (napi_create_async_work(env, nullptr, resourceName, execute, complete, context,
    &context->work) != napi_ok) {
    return false;
  }
  if (napi_queue_async_work(env, context->work) != napi_ok) {
    return false;
  }
  *promiseOut = promise;
  return true;
}

void finishWork(WorkBase* context) {
  if (context->work != nullptr) {
    napi_delete_async_work(context->env, context->work);
    context->work = nullptr;
  }
}

void rejectWork(WorkBase* context) {
  napi_value error = makeError(context->env, context->error.code, context->error.message);
  napi_reject_deferred(context->env, context->deferred, error);
}

void resolveUndefined(WorkBase* context) {
  napi_value value = nullptr;
  napi_get_undefined(context->env, &value);
  napi_resolve_deferred(context->env, context->deferred, value);
}

void resolveBoolean(WorkBase* context, bool value) {
  napi_value result = nullptr;
  napi_get_boolean(context->env, value, &result);
  napi_resolve_deferred(context->env, context->deferred, result);
}

void resolveInt32(WorkBase* context, int32_t value) {
  napi_value result = nullptr;
  napi_create_int32(context->env, value, &result);
  napi_resolve_deferred(context->env, context->deferred, result);
}

std::shared_ptr<SmbSession> lookupConnection(napi_env env, napi_value value) {
  int32_t handle = 0;
  if (!getInt32Arg(env, value, handle)) {
    throwError(env, SMB_ERR_PROTOCOL, "invalid smb connection handle");
    return nullptr;
  }
  std::lock_guard<std::mutex> lock(g_registryMutex);
  auto it = g_connections.find(handle);
  if (it == g_connections.end()) {
    throwError(env, SMB_ERR_PROTOCOL, "smb connection handle not found");
    return nullptr;
  }
  return it->second;
}

bool lookupFile(napi_env env, napi_value value, NativeFileRef& out) {
  int32_t handle = 0;
  if (!getInt32Arg(env, value, handle)) {
    throwError(env, SMB_ERR_PROTOCOL, "invalid smb file handle");
    return false;
  }
  std::lock_guard<std::mutex> lock(g_registryMutex);
  auto it = g_files.find(handle);
  if (it == g_files.end()) {
    throwError(env, SMB_ERR_PROTOCOL, "smb file handle not found");
    return false;
  }
  out = it->second;
  return true;
}

// ---------- connect ----------

struct ConnectContext : WorkBase {
  std::string host;
  int32_t port = 445;
  std::string username;
  std::string password;
  std::string share;
  std::string basePath;
  int32_t timeoutSec = 15;
  std::shared_ptr<SmbSession> session;
};

void connectExecute(napi_env, void* data) {
  auto* context = static_cast<ConnectContext*>(data);
  context->session = std::make_shared<SmbSession>();
  context->ok = context->session->connect(context->host, context->port, context->username,
    context->password, context->share, context->basePath, context->timeoutSec, context->error);
  context->password.clear();
}

void connectComplete(napi_env env, napi_status status, void* data) {
  auto* context = static_cast<ConnectContext*>(data);
  if (status != napi_ok) {
    context->error.code = SMB_ERR_NETWORK;
    context->error.message = "smb connect worker failed";
    context->ok = false;
  }
  if (!context->ok) {
    rejectWork(context);
  } else {
    int32_t handle = 0;
    {
      std::lock_guard<std::mutex> lock(g_registryMutex);
      handle = g_nextConnectionHandle++;
      if (g_nextConnectionHandle <= 0) {
        g_nextConnectionHandle = 1;
      }
      g_connections[handle] = context->session;
    }
    resolveInt32(context, handle);
  }
  finishWork(context);
  delete context;
  (void)env;
}

napi_value connect(napi_env env, napi_callback_info info) {
  size_t argc = 7;
  napi_value args[7] = {nullptr};
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc < 7) {
    throwError(env, SMB_ERR_PROTOCOL, "connect expects 7 arguments");
    return nullptr;
  }
  auto* context = new ConnectContext();
  if (!getStringArg(env, args[0], context->host) ||
      !getInt32Arg(env, args[1], context->port) ||
      !getStringArg(env, args[2], context->username) ||
      !getStringArg(env, args[3], context->password) ||
      !getStringArg(env, args[4], context->share) ||
      !getStringArg(env, args[5], context->basePath) ||
      !getInt32Arg(env, args[6], context->timeoutSec)) {
    delete context;
    throwError(env, SMB_ERR_PROTOCOL, "invalid connect arguments");
    return nullptr;
  }
  napi_value promise = nullptr;
  if (!queueWork(env, &promise, "smbConnect", connectExecute, connectComplete, context)) {
    delete context;
    throwError(env, SMB_ERR_IO, "failed to queue smb connect");
    return nullptr;
  }
  return promise;
}

// ---------- list / stat ----------

struct ListContext : WorkBase {
  std::shared_ptr<SmbSession> session;
  std::string path;
  std::vector<SmbEntryInfo> entries;
};

void listExecute(napi_env, void* data) {
  auto* context = static_cast<ListContext*>(data);
  context->ok = context->session->list(context->path, context->entries, context->error);
}

napi_value entryToJs(napi_env env, const SmbEntryInfo& entry) {
  napi_value object = nullptr;
  napi_create_object(env, &object);
  napi_value name = nullptr;
  napi_create_string_utf8(env, entry.name.c_str(), NAPI_AUTO_LENGTH, &name);
  napi_set_named_property(env, object, "name", name);
  napi_value isDirectory = nullptr;
  napi_get_boolean(env, entry.isDirectory, &isDirectory);
  napi_set_named_property(env, object, "isDirectory", isDirectory);
  napi_value size = nullptr;
  napi_create_int64(env, static_cast<int64_t>(entry.size), &size);
  napi_set_named_property(env, object, "size", size);
  napi_value modifiedAt = nullptr;
  napi_create_int64(env, entry.modifiedAtSec, &modifiedAt);
  napi_set_named_property(env, object, "modifiedAtSec", modifiedAt);
  return object;
}

void listComplete(napi_env env, napi_status status, void* data) {
  auto* context = static_cast<ListContext*>(data);
  if (status != napi_ok) {
    context->error.code = SMB_ERR_NETWORK;
    context->error.message = "smb list worker failed";
    context->ok = false;
  }
  if (!context->ok) {
    rejectWork(context);
  } else {
    napi_value array = nullptr;
    napi_create_array_with_length(env, context->entries.size(), &array);
    for (size_t i = 0; i < context->entries.size(); i++) {
      napi_set_element(env, array, static_cast<uint32_t>(i), entryToJs(env, context->entries[i]));
    }
    napi_resolve_deferred(env, context->deferred, array);
  }
  finishWork(context);
  delete context;
}

napi_value list(napi_env env, napi_callback_info info) {
  size_t argc = 2;
  napi_value args[2] = {nullptr};
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc < 2) {
    throwError(env, SMB_ERR_PROTOCOL, "list expects 2 arguments");
    return nullptr;
  }
  auto* context = new ListContext();
  context->session = lookupConnection(env, args[0]);
  if (context->session == nullptr) {
    delete context;
    return nullptr;
  }
  if (!getStringArg(env, args[1], context->path)) {
    delete context;
    throwError(env, SMB_ERR_PROTOCOL, "invalid list arguments");
    return nullptr;
  }
  napi_value promise = nullptr;
  if (!queueWork(env, &promise, "smbList", listExecute, listComplete, context)) {
    delete context;
    throwError(env, SMB_ERR_IO, "failed to queue smb list");
    return nullptr;
  }
  return promise;
}

struct StatContext : WorkBase {
  std::shared_ptr<SmbSession> session;
  std::string path;
  SmbStatInfo stat;
};

void statExecute(napi_env, void* data) {
  auto* context = static_cast<StatContext*>(data);
  context->ok = context->session->stat(context->path, context->stat, context->error);
}

void statComplete(napi_env env, napi_status status, void* data) {
  auto* context = static_cast<StatContext*>(data);
  if (status != napi_ok) {
    context->error.code = SMB_ERR_NETWORK;
    context->error.message = "smb stat worker failed";
    context->ok = false;
  }
  if (!context->ok) {
    rejectWork(context);
  } else {
    napi_value object = nullptr;
    napi_create_object(env, &object);
    napi_value isDirectory = nullptr;
    napi_get_boolean(env, context->stat.isDirectory, &isDirectory);
    napi_set_named_property(env, object, "isDirectory", isDirectory);
    napi_value size = nullptr;
    napi_create_int64(env, static_cast<int64_t>(context->stat.size), &size);
    napi_set_named_property(env, object, "size", size);
    napi_value modifiedAt = nullptr;
    napi_create_int64(env, context->stat.modifiedAtSec, &modifiedAt);
    napi_set_named_property(env, object, "modifiedAtSec", modifiedAt);
    napi_resolve_deferred(env, context->deferred, object);
  }
  finishWork(context);
  delete context;
}

napi_value stat(napi_env env, napi_callback_info info) {
  size_t argc = 2;
  napi_value args[2] = {nullptr};
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc < 2) {
    throwError(env, SMB_ERR_PROTOCOL, "stat expects 2 arguments");
    return nullptr;
  }
  auto* context = new StatContext();
  context->session = lookupConnection(env, args[0]);
  if (context->session == nullptr) {
    delete context;
    return nullptr;
  }
  if (!getStringArg(env, args[1], context->path)) {
    delete context;
    throwError(env, SMB_ERR_PROTOCOL, "invalid stat arguments");
    return nullptr;
  }
  napi_value promise = nullptr;
  if (!queueWork(env, &promise, "smbStat", statExecute, statComplete, context)) {
    delete context;
    throwError(env, SMB_ERR_IO, "failed to queue smb stat");
    return nullptr;
  }
  return promise;
}

// ---------- openRead / openWrite ----------

struct OpenReadContext : WorkBase {
  std::shared_ptr<SmbSession> session;
  std::string path;
  int64_t localFileId = 0;
  uint64_t size = 0;
};

void openReadExecute(napi_env, void* data) {
  auto* context = static_cast<OpenReadContext*>(data);
  context->ok = context->session->openRead(context->path, context->localFileId,
    context->size, context->error);
}

void openReadComplete(napi_env env, napi_status status, void* data) {
  auto* context = static_cast<OpenReadContext*>(data);
  if (status != napi_ok) {
    context->error.code = SMB_ERR_NETWORK;
    context->error.message = "smb open read worker failed";
    context->ok = false;
  }
  if (!context->ok) {
    rejectWork(context);
  } else {
    int32_t fileHandle = 0;
    {
      std::lock_guard<std::mutex> lock(g_registryMutex);
      fileHandle = g_nextFileHandle++;
      if (g_nextFileHandle <= 0) {
        g_nextFileHandle = 1;
      }
      NativeFileRef ref;
      ref.session = context->session;
      ref.localId = context->localFileId;
      g_files[fileHandle] = ref;
    }
    napi_value object = nullptr;
    napi_create_object(env, &object);
    napi_value handleValue = nullptr;
    napi_create_int32(env, fileHandle, &handleValue);
    napi_set_named_property(env, object, "fileHandle", handleValue);
    napi_value sizeValue = nullptr;
    napi_create_int64(env, static_cast<int64_t>(context->size), &sizeValue);
    napi_set_named_property(env, object, "size", sizeValue);
    napi_resolve_deferred(env, context->deferred, object);
  }
  finishWork(context);
  delete context;
}

napi_value openRead(napi_env env, napi_callback_info info) {
  size_t argc = 2;
  napi_value args[2] = {nullptr};
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc < 2) {
    throwError(env, SMB_ERR_PROTOCOL, "openRead expects 2 arguments");
    return nullptr;
  }
  auto* context = new OpenReadContext();
  context->session = lookupConnection(env, args[0]);
  if (context->session == nullptr) {
    delete context;
    return nullptr;
  }
  if (!getStringArg(env, args[1], context->path)) {
    throwError(env, SMB_ERR_PROTOCOL, "invalid openRead arguments");
    delete context;
    return nullptr;
  }
  napi_value promise = nullptr;
  if (!queueWork(env, &promise, "smbOpenRead", openReadExecute, openReadComplete, context)) {
    delete context;
    throwError(env, SMB_ERR_IO, "failed to queue smb openRead");
    return nullptr;
  }
  return promise;
}

struct OpenWriteContext : WorkBase {
  std::shared_ptr<SmbSession> session;
  std::string path;
  int64_t localFileId = 0;
};

void openWriteExecute(napi_env, void* data) {
  auto* context = static_cast<OpenWriteContext*>(data);
  context->ok = context->session->openWrite(context->path, context->localFileId, context->error);
}

void openWriteComplete(napi_env env, napi_status status, void* data) {
  auto* context = static_cast<OpenWriteContext*>(data);
  if (status != napi_ok) {
    context->error.code = SMB_ERR_NETWORK;
    context->error.message = "smb open write worker failed";
    context->ok = false;
  }
  if (!context->ok) {
    rejectWork(context);
  } else {
    int32_t fileHandle = 0;
    {
      std::lock_guard<std::mutex> lock(g_registryMutex);
      fileHandle = g_nextFileHandle++;
      if (g_nextFileHandle <= 0) {
        g_nextFileHandle = 1;
      }
      NativeFileRef ref;
      ref.session = context->session;
      ref.localId = context->localFileId;
      g_files[fileHandle] = ref;
    }
    resolveInt32(context, fileHandle);
  }
  finishWork(context);
  delete context;
}

napi_value openWrite(napi_env env, napi_callback_info info) {
  size_t argc = 2;
  napi_value args[2] = {nullptr};
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc < 2) {
    throwError(env, SMB_ERR_PROTOCOL, "openWrite expects 2 arguments");
    return nullptr;
  }
  auto* context = new OpenWriteContext();
  context->session = lookupConnection(env, args[0]);
  if (context->session == nullptr) {
    delete context;
    return nullptr;
  }
  if (!getStringArg(env, args[1], context->path)) {
    throwError(env, SMB_ERR_PROTOCOL, "invalid openWrite arguments");
    delete context;
    return nullptr;
  }
  napi_value promise = nullptr;
  if (!queueWork(env, &promise, "smbOpenWrite", openWriteExecute, openWriteComplete, context)) {
    delete context;
    throwError(env, SMB_ERR_IO, "failed to queue smb openWrite");
    return nullptr;
  }
  return promise;
}

// ---------- read / write / closeFile ----------

struct ReadContext : WorkBase {
  std::shared_ptr<SmbSession> session;
  int64_t localFileId = 0;
  int64_t offset = 0;
  int32_t length = 0;
  std::vector<uint8_t> data;
};

void readExecute(napi_env, void* data) {
  auto* context = static_cast<ReadContext*>(data);
  context->ok = context->session->read(context->localFileId,
    context->offset < 0 ? 0 : static_cast<uint64_t>(context->offset),
    context->length < 0 ? 0 : static_cast<uint32_t>(context->length),
    context->data, context->error);
}

void readComplete(napi_env env, napi_status status, void* data) {
  auto* context = static_cast<ReadContext*>(data);
  if (status != napi_ok) {
    context->error.code = SMB_ERR_NETWORK;
    context->error.message = "smb read worker failed";
    context->ok = false;
  }
  if (!context->ok) {
    rejectWork(context);
  } else {
    void* buffer = nullptr;
    napi_value arrayBuffer = nullptr;
    napi_create_arraybuffer(env, context->data.size(), &buffer, &arrayBuffer);
    if (buffer != nullptr && !context->data.empty()) {
      std::memcpy(buffer, context->data.data(), context->data.size());
    }
    napi_resolve_deferred(env, context->deferred, arrayBuffer);
  }
  finishWork(context);
  delete context;
}

napi_value read(napi_env env, napi_callback_info info) {
  size_t argc = 3;
  napi_value args[3] = {nullptr};
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc < 3) {
    throwError(env, SMB_ERR_PROTOCOL, "read expects 3 arguments");
    return nullptr;
  }
  NativeFileRef ref;
  if (!lookupFile(env, args[0], ref)) {
    return nullptr;
  }
  auto* context = new ReadContext();
  context->session = ref.session;
  context->localFileId = ref.localId;
  if (!getInt64Arg(env, args[1], context->offset) ||
      !getInt32Arg(env, args[2], context->length)) {
    delete context;
    throwError(env, SMB_ERR_PROTOCOL, "invalid read arguments");
    return nullptr;
  }
  napi_value promise = nullptr;
  if (!queueWork(env, &promise, "smbRead", readExecute, readComplete, context)) {
    delete context;
    throwError(env, SMB_ERR_IO, "failed to queue smb read");
    return nullptr;
  }
  return promise;
}

struct WriteContext : WorkBase {
  std::shared_ptr<SmbSession> session;
  int64_t localFileId = 0;
  int64_t offset = 0;
  std::vector<uint8_t> data;
  uint32_t written = 0;
};

void writeExecute(napi_env, void* data) {
  auto* context = static_cast<WriteContext*>(data);
  context->ok = context->session->write(context->localFileId,
    context->offset < 0 ? 0 : static_cast<uint64_t>(context->offset),
    context->data.data(), static_cast<uint32_t>(context->data.size()),
    context->written, context->error);
}

void writeComplete(napi_env env, napi_status status, void* data) {
  auto* context = static_cast<WriteContext*>(data);
  if (status != napi_ok) {
    context->error.code = SMB_ERR_NETWORK;
    context->error.message = "smb write worker failed";
    context->ok = false;
  }
  if (!context->ok) {
    rejectWork(context);
  } else {
    resolveInt32(context, static_cast<int32_t>(context->written));
  }
  finishWork(context);
  delete context;
}

napi_value write(napi_env env, napi_callback_info info) {
  size_t argc = 3;
  napi_value args[3] = {nullptr};
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc < 3) {
    throwError(env, SMB_ERR_PROTOCOL, "write expects 3 arguments");
    return nullptr;
  }
  NativeFileRef ref;
  if (!lookupFile(env, args[0], ref)) {
    return nullptr;
  }
  auto* context = new WriteContext();
  context->session = ref.session;
  context->localFileId = ref.localId;
  if (!getInt64Arg(env, args[1], context->offset)) {
    delete context;
    throwError(env, SMB_ERR_PROTOCOL, "invalid write offset");
    return nullptr;
  }
  void* bufferData = nullptr;
  size_t bufferLength = 0;
  if (napi_get_arraybuffer_info(env, args[2], &bufferData, &bufferLength) != napi_ok) {
    delete context;
    throwError(env, SMB_ERR_PROTOCOL, "invalid write buffer");
    return nullptr;
  }
  if (bufferData != nullptr && bufferLength > 0) {
    const auto* bytes = static_cast<const uint8_t*>(bufferData);
    context->data.assign(bytes, bytes + bufferLength);
  }
  napi_value promise = nullptr;
  if (!queueWork(env, &promise, "smbWrite", writeExecute, writeComplete, context)) {
    delete context;
    throwError(env, SMB_ERR_IO, "failed to queue smb write");
    return nullptr;
  }
  return promise;
}

struct CloseFileContext : WorkBase {
  std::shared_ptr<SmbSession> session;
  int64_t localFileId = 0;
  int32_t globalFileHandle = 0;
};

void closeFileExecute(napi_env, void* data) {
  auto* context = static_cast<CloseFileContext*>(data);
  context->ok = context->session->closeFile(context->localFileId, context->error);
}

void closeFileComplete(napi_env env, napi_status status, void* data) {
  auto* context = static_cast<CloseFileContext*>(data);
  if (status != napi_ok) {
    context->error.code = SMB_ERR_NETWORK;
    context->error.message = "smb close file worker failed";
    context->ok = false;
  }
  {
    std::lock_guard<std::mutex> lock(g_registryMutex);
    g_files.erase(context->globalFileHandle);
  }
  if (!context->ok) {
    rejectWork(context);
  } else {
    resolveUndefined(context);
  }
  finishWork(context);
  delete context;
}

napi_value closeFile(napi_env env, napi_callback_info info) {
  size_t argc = 1;
  napi_value args[1] = {nullptr};
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc < 1) {
    throwError(env, SMB_ERR_PROTOCOL, "closeFile expects 1 argument");
    return nullptr;
  }
  int32_t handle = 0;
  if (!getInt32Arg(env, args[0], handle)) {
    throwError(env, SMB_ERR_PROTOCOL, "invalid closeFile handle");
    return nullptr;
  }
  NativeFileRef ref;
  {
    std::lock_guard<std::mutex> lock(g_registryMutex);
    auto it = g_files.find(handle);
    if (it == g_files.end()) {
      throwError(env, SMB_ERR_PROTOCOL, "smb file handle not found");
      return nullptr;
    }
    ref = it->second;
  }
  auto* context = new CloseFileContext();
  context->session = ref.session;
  context->localFileId = ref.localId;
  context->globalFileHandle = handle;
  napi_value promise = nullptr;
  if (!queueWork(env, &promise, "smbCloseFile", closeFileExecute, closeFileComplete, context)) {
    delete context;
    throwError(env, SMB_ERR_IO, "failed to queue smb closeFile");
    return nullptr;
  }
  return promise;
}

// ---------- mkdir / rename / unlink ----------

struct MkdirContext : WorkBase {
  std::shared_ptr<SmbSession> session;
  std::string path;
  bool created = false;
};

void mkdirExecute(napi_env, void* data) {
  auto* context = static_cast<MkdirContext*>(data);
  context->ok = context->session->mkdir(context->path, context->created, context->error);
}

void mkdirComplete(napi_env env, napi_status status, void* data) {
  auto* context = static_cast<MkdirContext*>(data);
  if (status != napi_ok) {
    context->error.code = SMB_ERR_NETWORK;
    context->error.message = "smb mkdir worker failed";
    context->ok = false;
  }
  if (!context->ok) {
    rejectWork(context);
  } else {
    resolveBoolean(context, context->created);
  }
  finishWork(context);
  delete context;
}

napi_value mkdir(napi_env env, napi_callback_info info) {
  size_t argc = 2;
  napi_value args[2] = {nullptr};
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc < 2) {
    throwError(env, SMB_ERR_PROTOCOL, "mkdir expects 2 arguments");
    return nullptr;
  }
  auto* context = new MkdirContext();
  context->session = lookupConnection(env, args[0]);
  if (context->session == nullptr) {
    delete context;
    return nullptr;
  }
  if (!getStringArg(env, args[1], context->path)) {
    delete context;
    throwError(env, SMB_ERR_PROTOCOL, "invalid mkdir arguments");
    return nullptr;
  }
  napi_value promise = nullptr;
  if (!queueWork(env, &promise, "smbMkdir", mkdirExecute, mkdirComplete, context)) {
    delete context;
    throwError(env, SMB_ERR_IO, "failed to queue smb mkdir");
    return nullptr;
  }
  return promise;
}

struct RenameContext : WorkBase {
  std::shared_ptr<SmbSession> session;
  std::string sourcePath;
  std::string destPath;
};

void renameExecute(napi_env, void* data) {
  auto* context = static_cast<RenameContext*>(data);
  context->ok = context->session->rename(context->sourcePath, context->destPath, context->error);
}

void renameComplete(napi_env env, napi_status status, void* data) {
  auto* context = static_cast<RenameContext*>(data);
  if (status != napi_ok) {
    context->error.code = SMB_ERR_NETWORK;
    context->error.message = "smb rename worker failed";
    context->ok = false;
  }
  if (!context->ok) {
    rejectWork(context);
  } else {
    resolveUndefined(context);
  }
  finishWork(context);
  delete context;
}

napi_value renameFile(napi_env env, napi_callback_info info) {
  size_t argc = 3;
  napi_value args[3] = {nullptr};
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc < 3) {
    throwError(env, SMB_ERR_PROTOCOL, "rename expects 3 arguments");
    return nullptr;
  }
  auto* context = new RenameContext();
  context->session = lookupConnection(env, args[0]);
  if (context->session == nullptr) {
    delete context;
    return nullptr;
  }
  if (!getStringArg(env, args[1], context->sourcePath) ||
      !getStringArg(env, args[2], context->destPath)) {
    delete context;
    throwError(env, SMB_ERR_PROTOCOL, "invalid rename arguments");
    return nullptr;
  }
  napi_value promise = nullptr;
  if (!queueWork(env, &promise, "smbRename", renameExecute, renameComplete, context)) {
    delete context;
    throwError(env, SMB_ERR_IO, "failed to queue smb rename");
    return nullptr;
  }
  return promise;
}

struct UnlinkContext : WorkBase {
  std::shared_ptr<SmbSession> session;
  std::string path;
};

void unlinkExecute(napi_env, void* data) {
  auto* context = static_cast<UnlinkContext*>(data);
  context->ok = context->session->unlink(context->path, context->error);
}

void unlinkComplete(napi_env env, napi_status status, void* data) {
  auto* context = static_cast<UnlinkContext*>(data);
  if (status != napi_ok) {
    context->error.code = SMB_ERR_NETWORK;
    context->error.message = "smb unlink worker failed";
    context->ok = false;
  }
  if (!context->ok) {
    rejectWork(context);
  } else {
    resolveUndefined(context);
  }
  finishWork(context);
  delete context;
}

napi_value unlink(napi_env env, napi_callback_info info) {
  size_t argc = 2;
  napi_value args[2] = {nullptr};
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc < 2) {
    throwError(env, SMB_ERR_PROTOCOL, "unlink expects 2 arguments");
    return nullptr;
  }
  auto* context = new UnlinkContext();
  context->session = lookupConnection(env, args[0]);
  if (context->session == nullptr) {
    delete context;
    return nullptr;
  }
  if (!getStringArg(env, args[1], context->path)) {
    delete context;
    throwError(env, SMB_ERR_PROTOCOL, "invalid unlink arguments");
    return nullptr;
  }
  napi_value promise = nullptr;
  if (!queueWork(env, &promise, "smbUnlink", unlinkExecute, unlinkComplete, context)) {
    delete context;
    throwError(env, SMB_ERR_IO, "failed to queue smb unlink");
    return nullptr;
  }
  return promise;
}

// ---------- close connection ----------

struct CloseContext : WorkBase {
  std::shared_ptr<SmbSession> session;
  int32_t handle = 0;
};

void closeExecute(napi_env, void* data) {
  auto* context = static_cast<CloseContext*>(data);
  context->session->shutdown();
  context->ok = true;
}

void closeComplete(napi_env env, napi_status status, void* data) {
  auto* context = static_cast<CloseContext*>(data);
  {
    std::lock_guard<std::mutex> lock(g_registryMutex);
    g_connections.erase(context->handle);
    for (auto it = g_files.begin(); it != g_files.end(); ) {
      if (it->second.session == context->session) {
        it = g_files.erase(it);
      } else {
        ++it;
      }
    }
  }
  if (status != napi_ok) {
    context->error.code = SMB_ERR_NETWORK;
    context->error.message = "smb close worker failed";
    context->ok = false;
  }
  if (!context->ok) {
    rejectWork(context);
  } else {
    resolveUndefined(context);
  }
  finishWork(context);
  delete context;
}

napi_value closeConnection(napi_env env, napi_callback_info info) {
  size_t argc = 1;
  napi_value args[1] = {nullptr};
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc < 1) {
    throwError(env, SMB_ERR_PROTOCOL, "close expects 1 argument");
    return nullptr;
  }
  int32_t handle = 0;
  if (!getInt32Arg(env, args[0], handle)) {
    throwError(env, SMB_ERR_PROTOCOL, "invalid close handle");
    return nullptr;
  }
  std::shared_ptr<SmbSession> session;
  {
    std::lock_guard<std::mutex> lock(g_registryMutex);
    auto it = g_connections.find(handle);
    if (it == g_connections.end()) {
      throwError(env, SMB_ERR_PROTOCOL, "smb connection handle not found");
      return nullptr;
    }
    session = it->second;
    g_connections.erase(it);
  }
  auto* context = new CloseContext();
  context->session = session;
  context->handle = handle;
  napi_value promise = nullptr;
  if (!queueWork(env, &promise, "smbClose", closeExecute, closeComplete, context)) {
    delete context;
    throwError(env, SMB_ERR_IO, "failed to queue smb close");
    return nullptr;
  }
  return promise;
}

napi_value Init(napi_env env, napi_value exports) {
  napi_property_descriptor properties[] = {
    {"connect", nullptr, connect, nullptr, nullptr, nullptr, napi_default, nullptr},
    {"stat", nullptr, stat, nullptr, nullptr, nullptr, napi_default, nullptr},
    {"list", nullptr, list, nullptr, nullptr, nullptr, napi_default, nullptr},
    {"openRead", nullptr, openRead, nullptr, nullptr, nullptr, napi_default, nullptr},
    {"read", nullptr, read, nullptr, nullptr, nullptr, napi_default, nullptr},
    {"openWrite", nullptr, openWrite, nullptr, nullptr, nullptr, napi_default, nullptr},
    {"write", nullptr, write, nullptr, nullptr, nullptr, napi_default, nullptr},
    {"closeFile", nullptr, closeFile, nullptr, nullptr, nullptr, napi_default, nullptr},
    {"mkdir", nullptr, mkdir, nullptr, nullptr, nullptr, napi_default, nullptr},
    {"rename", nullptr, renameFile, nullptr, nullptr, nullptr, napi_default, nullptr},
    {"unlink", nullptr, unlink, nullptr, nullptr, nullptr, napi_default, nullptr},
    {"close", nullptr, closeConnection, nullptr, nullptr, nullptr, napi_default, nullptr},
  };
  napi_define_properties(env, exports,
    sizeof(properties) / sizeof(properties[0]), properties);
  return exports;
}

napi_module g_smbModule = {
  1,
  0,
  nullptr,
  Init,
  "nightsea_smb",
  nullptr,
  {0},
};

}  // namespace

extern "C" __attribute__((constructor)) void RegisterSmbModule(void) {
  napi_module_register(&g_smbModule);
}
