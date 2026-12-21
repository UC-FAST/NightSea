#include "napi/native_api.h"

#include <cmath>
#include <cstdint>
#include <new>
#include <string>
#include <vector>

#include "loudness_decoder.h"

namespace {

using nightsea::LoudnessAnalysisResult;

struct AnalyzeWork {
  napi_env env = nullptr;
  napi_async_work work = nullptr;
  napi_deferred deferred = nullptr;
  std::string path;
  int64_t timeout_ms = 0;
  LoudnessAnalysisResult result;
};

bool get_string_arg(napi_env env, napi_value value, std::string& out) {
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

bool get_timeout_arg(napi_env env, napi_value value, int64_t& out) {
  napi_valuetype type = napi_undefined;
  if (napi_typeof(env, value, &type) != napi_ok || type != napi_number) {
    return false;
  }
  double raw = 0.0;
  if (napi_get_value_double(env, value, &raw) != napi_ok) {
    return false;
  }
  if (!std::isfinite(raw) || raw <= 0.0 || raw > 3600000.0) {
    return false;
  }
  out = static_cast<int64_t>(raw);
  return out > 0;
}

void set_bool_property(napi_env env, napi_value object, const char* name, bool value) {
  napi_value property = nullptr;
  if (napi_get_boolean(env, value, &property) == napi_ok) {
    napi_set_named_property(env, object, name, property);
  }
}

void set_int32_property(napi_env env, napi_value object, const char* name, int32_t value) {
  napi_value property = nullptr;
  if (napi_create_int32(env, value, &property) == napi_ok) {
    napi_set_named_property(env, object, name, property);
  }
}

void set_int64_property(napi_env env, napi_value object, const char* name, int64_t value) {
  napi_value property = nullptr;
  if (napi_create_int64(env, value, &property) == napi_ok) {
    napi_set_named_property(env, object, name, property);
  }
}

void set_double_property(napi_env env, napi_value object, const char* name, double value) {
  napi_value property = nullptr;
  if (napi_create_double(env, value, &property) == napi_ok) {
    napi_set_named_property(env, object, name, property);
  }
}

napi_value make_result(napi_env env, const LoudnessAnalysisResult& result) {
  napi_value object = nullptr;
  if (napi_create_object(env, &object) != napi_ok || object == nullptr) {
    return nullptr;
  }
  set_bool_property(env, object, "ok", result.ok);
  set_int32_property(env, object, "errorCode", result.error_code);
  set_double_property(env, object, "lufs", result.lufs);
  set_double_property(env, object, "peak", result.peak);
  set_int32_property(env, object, "sampleRate", result.sample_rate);
  set_int32_property(env, object, "channels", result.channels);
  set_int64_property(env, object, "durationMs", result.duration_ms);
  set_int64_property(env, object, "scanMs", result.scan_ms);
  set_int64_property(env, object, "blockCount", result.block_count);
  return object;
}

napi_value make_error_value(napi_env env, const char* message) {
  napi_value message_value = nullptr;
  napi_create_string_utf8(env, message, NAPI_AUTO_LENGTH, &message_value);
  napi_value error_value = nullptr;
  napi_create_error(env, nullptr, message_value, &error_value);
  return error_value;
}

void analyze_execute(napi_env env, void* data) {
  (void)env;
  AnalyzeWork* context = static_cast<AnalyzeWork*>(data);
  try {
    context->result = nightsea::analyze_audio_file(context->path, context->timeout_ms);
  } catch (...) {
    context->result = LoudnessAnalysisResult();
    context->result.ok = false;
    context->result.error_code = nightsea::LOUDNESS_ERR_INTERNAL;
  }
}

void analyze_complete(napi_env env, napi_status status, void* data) {
  AnalyzeWork* context = static_cast<AnalyzeWork*>(data);
  if (status != napi_ok) {
    napi_value error = make_error_value(env, "loudness analysis worker failed");
    napi_reject_deferred(env, context->deferred, error);
  } else {
    napi_value result = make_result(env, context->result);
    if (result == nullptr) {
      napi_value error = make_error_value(env, "loudness result creation failed");
      napi_reject_deferred(env, context->deferred, error);
    } else {
      napi_resolve_deferred(env, context->deferred, result);
    }
  }
  if (context->work != nullptr) {
    napi_delete_async_work(env, context->work);
    context->work = nullptr;
  }
  delete context;
}

napi_value analyzeFile(napi_env env, napi_callback_info info) {
  size_t argc = 2;
  napi_value args[2] = {nullptr, nullptr};
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc < 2) {
    napi_throw_error(env, nullptr, "analyzeFile expects (path, timeoutMs)");
    return nullptr;
  }
  AnalyzeWork* context = new (std::nothrow) AnalyzeWork();
  if (context == nullptr) {
    napi_throw_error(env, nullptr, "allocate loudness work failed");
    return nullptr;
  }
  int64_t timeout_ms = 0;
  if (!get_string_arg(env, args[0], context->path) || !get_timeout_arg(env, args[1], timeout_ms)) {
    delete context;
    napi_throw_error(env, nullptr, "invalid analyzeFile arguments");
    return nullptr;
  }
  context->timeout_ms = timeout_ms;
  context->env = env;

  napi_value promise = nullptr;
  if (napi_create_promise(env, &context->deferred, &promise) != napi_ok) {
    delete context;
    napi_throw_error(env, nullptr, "create loudness promise failed");
    return nullptr;
  }
  napi_value resource_name = nullptr;
  if (napi_create_string_utf8(env, "loudnessAnalyze", NAPI_AUTO_LENGTH, &resource_name) != napi_ok ||
    napi_create_async_work(env, nullptr, resource_name, analyze_execute, analyze_complete, context,
      &context->work) != napi_ok ||
    napi_queue_async_work(env, context->work) != napi_ok) {
    if (context->work != nullptr) {
      napi_delete_async_work(env, context->work);
      context->work = nullptr;
    }
    napi_value error = make_error_value(env, "queue loudness analysis failed");
    napi_reject_deferred(env, context->deferred, error);
    delete context;
    return promise;
  }
  return promise;
}

napi_value Init(napi_env env, napi_value exports) {
  napi_property_descriptor properties[] = {
    {"analyzeFile", nullptr, analyzeFile, nullptr, nullptr, nullptr, napi_default, nullptr},
  };
  napi_define_properties(env, exports, sizeof(properties) / sizeof(properties[0]), properties);
  return exports;
}

napi_module g_loudnessModule = {
  1,
  0,
  nullptr,
  Init,
  "nightsea_loudness",
  nullptr,
  {0},
};

}  // namespace

extern "C" __attribute__((constructor)) void RegisterLoudnessModule(void) {
  napi_module_register(&g_loudnessModule);
}
