#include "smb_bridge.h"

#include <cerrno>
#include <cstdio>
#include <cstring>
#include <fcntl.h>
#include <mutex>
#include <unistd.h>

extern "C" {
#include <smb2/smb2.h>
#include <smb2/libsmb2.h>
#include <smb2/smb2-errors.h>
}

namespace {

constexpr uint32_t DEFAULT_IO_SIZE = 64 * 1024;
constexpr int EAGAIN_RETRY_LIMIT = 1000;
std::once_flag g_randomProviderOnce;

std::string sanitizeMessage(const std::string& input) {
  std::string output;
  output.reserve(input.size() > 512 ? 512 : input.size());
  for (size_t i = 0; i < input.size() && output.size() < 512; i++) {
    const unsigned char ch = static_cast<unsigned char>(input[i]);
    if (ch == '\r' || ch == '\n' || ch == '\t') {
      output.push_back(' ');
    } else if (ch >= 0x20 && ch != 0x7f) {
      output.push_back(static_cast<char>(ch));
    }
  }
  return output;
}

int32_t mapNtStatus(uint32_t status) {
  switch (status) {
    case SMB2_STATUS_LOGON_FAILURE:
    case SMB2_STATUS_ACCESS_DENIED:
    case SMB2_STATUS_NETWORK_ACCESS_DENIED:
    case SMB2_STATUS_ACCOUNT_DISABLED:
    case SMB2_STATUS_PASSWORD_EXPIRED:
      return SMB_ERR_AUTH;
    case SMB2_STATUS_OBJECT_NAME_NOT_FOUND:
    case SMB2_STATUS_OBJECT_PATH_NOT_FOUND:
    case SMB2_STATUS_OBJECT_PATH_SYNTAX_BAD:
    case SMB2_STATUS_BAD_NETWORK_NAME:
    case SMB2_STATUS_NO_SUCH_FILE:
    case SMB2_STATUS_NOT_FOUND:
    case SMB2_STATUS_NETWORK_NAME_DELETED:
      return SMB_ERR_NOT_FOUND;
    case SMB2_STATUS_NETWORK_UNREACHABLE:
    case SMB2_STATUS_HOST_UNREACHABLE:
    case SMB2_STATUS_CONNECTION_RESET:
    case SMB2_STATUS_CONNECTION_REFUSED:
    case SMB2_STATUS_USER_SESSION_DELETED:
    case SMB2_STATUS_SHUTDOWN:
      return SMB_ERR_NETWORK;
    case SMB2_STATUS_IO_TIMEOUT:
      return SMB_ERR_TIMEOUT;
    case SMB2_STATUS_NOT_SUPPORTED:
    case SMB2_STATUS_NOT_IMPLEMENTED:
    case SMB2_STATUS_INVALID_DEVICE_REQUEST:
      return SMB_ERR_UNSUPPORTED;
    case SMB2_STATUS_OBJECT_NAME_COLLISION:
      return SMB_ERR_COLLISION;
    case SMB2_STATUS_SHARING_VIOLATION:
      return SMB_ERR_IO;
    default:
      return SMB_ERR_PROTOCOL;
  }
}

int32_t mapErrnoValue(int value) {
  switch (value) {
    case EACCES:
    case EPERM:
      return SMB_ERR_AUTH;
    case ENOENT:
    case ENOTDIR:
      return SMB_ERR_NOT_FOUND;
    case ETIMEDOUT:
      return SMB_ERR_TIMEOUT;
    case ECONNREFUSED:
    case ECONNRESET:
    case ENETUNREACH:
    case EHOSTUNREACH:
    case ENETDOWN:
    case EPIPE:
    case EAGAIN:
      return SMB_ERR_NETWORK;
    case EEXIST:
      return SMB_ERR_COLLISION;
    case EINVAL:
    case EOPNOTSUPP:
    case ENOSYS:
      return SMB_ERR_UNSUPPORTED;
    case EIO:
      return SMB_ERR_IO;
    default:
      return SMB_ERR_PROTOCOL;
  }
}

std::string normalizeLogicalPath(const std::string& path) {
  std::string source = path;
  for (size_t i = 0; i < source.size(); i++) {
    if (source[i] == '\\') {
      source[i] = '/';
    }
  }
  std::string result;
  result.reserve(source.size() + 1);
  bool previousSlash = false;
  for (size_t i = 0; i < source.size(); i++) {
    const char ch = source[i];
    if (ch == '/') {
      if (result.empty()) {
        result.push_back('/');
      } else if (!previousSlash) {
        result.push_back('/');
      }
      previousSlash = true;
    } else {
      result.push_back(ch);
      previousSlash = false;
    }
  }
  if (result.empty()) {
    return "/";
  }
  if (result.size() > 1 && result.back() == '/') {
    result.pop_back();
  }
  return result;
}

std::string toSmbPath(const std::string& path) {
  std::string normalized = normalizeLogicalPath(path);
  if (normalized == "/") {
    return "";
  }
  if (!normalized.empty() && normalized[0] == '/') {
    normalized.erase(normalized.begin());
  }
  return normalized;
}

int nightsea_random_bytes(void* buf, size_t len) {
  uint8_t* output = static_cast<uint8_t*>(buf);
  int fd = open("/dev/urandom", O_RDONLY | O_CLOEXEC);
  if (fd < 0) {
    return errno > 0 ? errno : EIO;
  }
  size_t done = 0;
  while (done < len) {
    ssize_t count = read(fd, output + done, len - done);
    if (count > 0) {
      done += static_cast<size_t>(count);
    } else if (count == 0) {
      close(fd);
      return EIO;
    } else if (errno != EINTR) {
      const int error = errno > 0 ? errno : EIO;
      close(fd);
      return error;
    }
  }
  close(fd);
  return 0;
}

}  // namespace

struct SmbSdkContext {};

SmbSession::SmbSession() {
  sdk_ = new SmbSdkContext();
}

SmbSession::~SmbSession() {
  shutdown();
  delete sdk_;
  sdk_ = nullptr;
}

uint32_t SmbSession::maxReadSize() {
  if (ctx_ == nullptr) {
    return DEFAULT_IO_SIZE;
  }
  uint32_t size = smb2_get_max_read_size(static_cast<struct smb2_context*>(ctx_));
  if (size == 0) {
    return DEFAULT_IO_SIZE;
  }
  return size;
}

uint32_t SmbSession::maxWriteSize() {
  if (ctx_ == nullptr) {
    return DEFAULT_IO_SIZE;
  }
  uint32_t size = smb2_get_max_write_size(static_cast<struct smb2_context*>(ctx_));
  if (size == 0) {
    return DEFAULT_IO_SIZE;
  }
  return size;
}

bool SmbSession::ensureOpen(SmbError& err) {
  if (closed_ || ctx_ == nullptr) {
    err.code = SMB_ERR_CANCELLED;
    err.message = "smb session closed";
    return false;
  }
  return true;
}

void SmbSession::fillError(const char* operation, int rc, SmbError& err) {
  struct smb2_context* context = static_cast<struct smb2_context*>(ctx_);
  uint32_t nterror = 0;
  std::string errorText;
  if (context != nullptr) {
    nterror = static_cast<uint32_t>(smb2_get_nterror(context));
    const char* message = smb2_get_error(context);
    if (message != nullptr) {
      errorText = message;
    }
  }
  if (nterror != 0 && nterror != SMB2_STATUS_SUCCESS) {
    err.code = mapNtStatus(nterror);
    char buffer[32];
    std::snprintf(buffer, sizeof(buffer), " (0x%08x)", nterror);
    err.message = sanitizeMessage(std::string(operation) + " failed" + buffer +
      (errorText.empty() ? "" : ": " + errorText));
    return;
  }
  const std::string lower = errorText;
  if (lower.find("resolve") != std::string::npos ||
      lower.find("Invalid address") != std::string::npos ||
      lower.find("Can not resolve") != std::string::npos) {
    err.code = SMB_ERR_DNS;
  } else if (rc < 0 && rc != -1) {
    err.code = mapErrnoValue(-rc);
  } else if (rc < 0) {
    err.code = SMB_ERR_NETWORK;
  } else {
    err.code = SMB_ERR_PROTOCOL;
  }
  err.message = sanitizeMessage(std::string(operation) + " failed" +
    (errorText.empty() ? "" : ": " + errorText));
}

bool SmbSession::connect(const std::string& host, int32_t port, const std::string& username,
  const std::string& password, const std::string& share, const std::string& basePath,
  int32_t timeoutSec, SmbError& err) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (ctx_ != nullptr) {
    err.code = SMB_ERR_PROTOCOL;
    err.message = "smb session already connected";
    return false;
  }
  if (host.empty() || share.empty()) {
    err.code = SMB_ERR_NOT_FOUND;
    err.message = "host or share is empty";
    return false;
  }
  std::call_once(g_randomProviderOnce, []() {
    smb2_set_random_provider(nightsea_random_bytes);
  });
  struct smb2_context* context = smb2_init_context();
  if (context == nullptr) {
    err.code = SMB_ERR_UNSUPPORTED;
    err.message = "failed to initialize smb context";
    return false;
  }
  ctx_ = context;
  smb2_set_timeout(context, timeoutSec > 0 ? timeoutSec : 15);
  smb2_set_version(context, SMB2_VERSION_ANY);
  smb2_set_security_mode(context, SMB2_NEGOTIATE_SIGNING_ENABLED);
  smb2_set_user(context, username.c_str());
  smb2_set_password(context, password.c_str());
  std::string server = host;
  if (server.find(':') != std::string::npos && server[0] != '[') {
    server = "[" + server + "]";
  }
  if (port > 0 && port != 445) {
    server += ":" + std::to_string(port);
  }
  const int rc = smb2_connect_share(context, server.c_str(), share.c_str(), username.c_str());
  if (rc != 0) {
    fillError("connect", rc, err);
    smb2_destroy_context(context);
    ctx_ = nullptr;
    return false;
  }
  const std::string normalizedBase = normalizeLogicalPath(basePath);
  if (normalizedBase != "/") {
    struct smb2_stat_64 statResult;
    std::memset(&statResult, 0, sizeof(statResult));
    const int statRc = smb2_stat(context, toSmbPath(normalizedBase).c_str(), &statResult);
    if (statRc != 0) {
      fillError("open root path", statRc, err);
      smb2_destroy_context(context);
      ctx_ = nullptr;
      return false;
    }
    const bool directory = statResult.smb2_type == SMB2_TYPE_DIRECTORY ||
      (statResult.smb2_attributes & SMB2_FILE_ATTRIBUTE_DIRECTORY) != 0;
    if (!directory) {
      err.code = SMB_ERR_NOT_FOUND;
      err.message = "root path is not a directory";
      smb2_destroy_context(context);
      ctx_ = nullptr;
      return false;
    }
  }
  closed_ = false;
  return true;
}

bool SmbSession::stat(const std::string& path, SmbStatInfo& out, SmbError& err) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (!ensureOpen(err)) {
    return false;
  }
  struct smb2_stat_64 result;
  std::memset(&result, 0, sizeof(result));
  const int rc = smb2_stat(static_cast<struct smb2_context*>(ctx_),
    toSmbPath(path).c_str(), &result);
  if (rc != 0) {
    fillError("stat", rc, err);
    return false;
  }
  out.isDirectory = result.smb2_type == SMB2_TYPE_DIRECTORY ||
    (result.smb2_attributes & SMB2_FILE_ATTRIBUTE_DIRECTORY) != 0;
  out.size = result.smb2_size;
  out.modifiedAtSec = static_cast<int64_t>(result.smb2_mtime);
  return true;
}

bool SmbSession::list(const std::string& path, std::vector<SmbEntryInfo>& out, SmbError& err) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (!ensureOpen(err)) {
    return false;
  }
  struct smb2_context* context = static_cast<struct smb2_context*>(ctx_);
  struct smb2dir* dir = smb2_opendir(context, toSmbPath(path).c_str());
  if (dir == nullptr) {
    fillError("list", -1, err);
    return false;
  }
  out.clear();
  struct smb2dirent* dirEntry = nullptr;
  while ((dirEntry = smb2_readdir(context, dir)) != nullptr) {
    if (dirEntry->name == nullptr) {
      continue;
    }
    const char* name = dirEntry->name;
    if (std::strcmp(name, ".") == 0 || std::strcmp(name, "..") == 0) {
      continue;
    }
    SmbEntryInfo entry;
    entry.name = name;
    entry.isDirectory = dirEntry->st.smb2_type == SMB2_TYPE_DIRECTORY ||
      (dirEntry->st.smb2_attributes & SMB2_FILE_ATTRIBUTE_DIRECTORY) != 0;
    entry.size = dirEntry->st.smb2_size;
    entry.modifiedAtSec = static_cast<int64_t>(dirEntry->st.smb2_mtime);
    out.push_back(entry);
  }
  smb2_closedir(context, dir);
  return true;
}

bool SmbSession::openRead(const std::string& path, int64_t& fileId, uint64_t& size,
  SmbError& err) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (!ensureOpen(err)) {
    return false;
  }
  struct smb2_context* context = static_cast<struct smb2_context*>(ctx_);
  struct smb2fh* handle = smb2_open(context, toSmbPath(path).c_str(), O_RDONLY);
  if (handle == nullptr) {
    fillError("open read", -1, err);
    return false;
  }
  struct smb2_stat_64 statResult;
  std::memset(&statResult, 0, sizeof(statResult));
  int statRc = smb2_fstat(context, handle, &statResult);
  if (statRc != 0) {
    statRc = smb2_stat(context, toSmbPath(path).c_str(), &statResult);
  }
  if (statRc != 0) {
    fillError("stat read", statRc, err);
    smb2_close(context, handle);
    return false;
  }
  fileId = nextFileId_++;
  files_[fileId] = handle;
  size = statResult.smb2_size;
  return true;
}

bool SmbSession::openWrite(const std::string& path, int64_t& fileId, SmbError& err) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (!ensureOpen(err)) {
    return false;
  }
  struct smb2_context* context = static_cast<struct smb2_context*>(ctx_);
  struct smb2fh* handle = smb2_open(context, toSmbPath(path).c_str(),
    O_WRONLY | O_CREAT | O_TRUNC);
  if (handle == nullptr) {
    fillError("open write", -1, err);
    return false;
  }
  fileId = nextFileId_++;
  files_[fileId] = handle;
  return true;
}

bool SmbSession::read(int64_t fileId, uint64_t offset, uint32_t maxLength,
  std::vector<uint8_t>& out, SmbError& err) {
  std::lock_guard<std::mutex> lock(mutex_);
  out.clear();
  if (!ensureOpen(err)) {
    return false;
  }
  std::map<int64_t, void*>::iterator it = files_.find(fileId);
  if (it == files_.end() || it->second == nullptr) {
    err.code = SMB_ERR_PROTOCOL;
    err.message = "smb file handle not found";
    return false;
  }
  struct smb2_context* context = static_cast<struct smb2_context*>(ctx_);
  uint32_t count = maxLength;
  const uint32_t limit = maxReadSize();
  if (count > limit) {
    count = limit;
  }
  if (count == 0) {
    return true;
  }
  out.resize(count);
  int rc = 0;
  for (int attempt = 0; attempt < EAGAIN_RETRY_LIMIT; attempt++) {
    rc = smb2_pread(context, static_cast<struct smb2fh*>(it->second), out.data(), count, offset);
    if (rc != -EAGAIN) {
      break;
    }
  }
  if (rc < 0) {
    fillError("read", rc, err);
    out.clear();
    return false;
  }
  out.resize(static_cast<size_t>(rc));
  return true;
}

bool SmbSession::write(int64_t fileId, uint64_t offset, const uint8_t* data, uint32_t length,
  uint32_t& written, SmbError& err) {
  std::lock_guard<std::mutex> lock(mutex_);
  written = 0;
  if (!ensureOpen(err)) {
    return false;
  }
  std::map<int64_t, void*>::iterator it = files_.find(fileId);
  if (it == files_.end() || it->second == nullptr) {
    err.code = SMB_ERR_PROTOCOL;
    err.message = "smb file handle not found";
    return false;
  }
  if (data == nullptr || length == 0) {
    return true;
  }
  struct smb2_context* context = static_cast<struct smb2_context*>(ctx_);
  uint32_t count = length;
  const uint32_t limit = maxWriteSize();
  if (count > limit) {
    count = limit;
  }
  int rc = 0;
  for (int attempt = 0; attempt < EAGAIN_RETRY_LIMIT; attempt++) {
    rc = smb2_pwrite(context, static_cast<struct smb2fh*>(it->second), data, count, offset);
    if (rc != -EAGAIN) {
      break;
    }
  }
  if (rc < 0) {
    fillError("write", rc, err);
    return false;
  }
  if (rc == 0) {
    err.code = SMB_ERR_IO;
    err.message = "smb write returned zero bytes";
    return false;
  }
  written = static_cast<uint32_t>(rc);
  return true;
}

bool SmbSession::closeFile(int64_t fileId, SmbError& err) {
  std::lock_guard<std::mutex> lock(mutex_);
  std::map<int64_t, void*>::iterator it = files_.find(fileId);
  if (it == files_.end()) {
    err.code = SMB_ERR_PROTOCOL;
    err.message = "smb file handle not found";
    return false;
  }
  void* handle = it->second;
  files_.erase(it);
  if (ctx_ == nullptr || closed_) {
    return true;
  }
  const int rc = smb2_close(static_cast<struct smb2_context*>(ctx_),
    static_cast<struct smb2fh*>(handle));
  if (rc != 0) {
    fillError("close file", rc, err);
    return false;
  }
  return true;
}

bool SmbSession::mkdir(const std::string& path, bool& created, SmbError& err) {
  std::lock_guard<std::mutex> lock(mutex_);
  created = false;
  if (!ensureOpen(err)) {
    return false;
  }
  struct smb2_context* context = static_cast<struct smb2_context*>(ctx_);
  const int rc = smb2_mkdir(context, toSmbPath(path).c_str());
  if (rc == 0) {
    created = true;
    return true;
  }
  const uint32_t nterror = static_cast<uint32_t>(smb2_get_nterror(context));
  if (nterror == SMB2_STATUS_OBJECT_NAME_COLLISION || -rc == EEXIST) {
    created = false;
    return true;
  }
  fillError("mkdir", rc, err);
  return false;
}

bool SmbSession::rename(const std::string& sourcePath, const std::string& destPath,
  SmbError& err) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (!ensureOpen(err)) {
    return false;
  }
  const int rc = smb2_rename(static_cast<struct smb2_context*>(ctx_),
    toSmbPath(sourcePath).c_str(), toSmbPath(destPath).c_str());
  if (rc != 0) {
    fillError("rename", rc, err);
    return false;
  }
  return true;
}

bool SmbSession::unlink(const std::string& path, SmbError& err) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (!ensureOpen(err)) {
    return false;
  }
  const int rc = smb2_unlink(static_cast<struct smb2_context*>(ctx_), toSmbPath(path).c_str());
  if (rc != 0) {
    fillError("unlink", rc, err);
    return false;
  }
  return true;
}

void SmbSession::shutdown() {
  std::lock_guard<std::mutex> lock(mutex_);
  if (closed_ && ctx_ == nullptr && files_.empty()) {
    return;
  }
  closed_ = true;
  struct smb2_context* context = static_cast<struct smb2_context*>(ctx_);
  if (context != nullptr) {
    for (std::map<int64_t, void*>::iterator it = files_.begin(); it != files_.end(); ++it) {
      if (it->second != nullptr) {
        smb2_close(context, static_cast<struct smb2fh*>(it->second));
      }
    }
  }
  files_.clear();
  if (context != nullptr) {
    smb2_destroy_context(context);
    ctx_ = nullptr;
  }
}
