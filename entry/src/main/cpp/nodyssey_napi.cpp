#include "napi/native_api.h"
#include "include/nodyssey_network.h"

#include <cstdlib>
#include <cstring>
#include <string>

namespace {

enum class OpKind {
    ExecuteRequest,
    DohLookup
};

struct AsyncNetWork {
    napi_async_work work = nullptr;
    napi_deferred deferred = nullptr;
    OpKind kind = OpKind::ExecuteRequest;
    std::string requestJson;
    std::string responseJson;
    bool ok = false;
};

bool ReadUtf8Arg(napi_env env, napi_value value, std::string &out) {
    napi_valuetype type = napi_undefined;
    if (napi_typeof(env, value, &type) != napi_ok || type != napi_string) {
        return false;
    }
    size_t len = 0;
    if (napi_get_value_string_utf8(env, value, nullptr, 0, &len) != napi_ok) {
        return false;
    }
    out.resize(len);
    size_t copied = 0;
    if (len > 0) {
        if (napi_get_value_string_utf8(env, value, &out[0], len + 1, &copied) != napi_ok) {
            return false;
        }
        out.resize(copied);
    }
    return true;
}

void ExecuteWorker(napi_env /*env*/, void *data) {
    auto *ctx = static_cast<AsyncNetWork *>(data);
    char *raw = nullptr;
    if (ctx->kind == OpKind::ExecuteRequest) {
        raw = nodyssey_network_execute(ctx->requestJson.c_str());
    } else {
        raw = nodyssey_network_doh_lookup(ctx->requestJson.c_str());
    }
    if (raw != nullptr) {
        ctx->responseJson.assign(raw);
        ctx->ok = true;
        nodyssey_network_free(raw);
    } else {
        ctx->responseJson = "{\"code\":0,\"headers\":[],\"body\":\"\",\"error\":\"native_null_result\",\"facts\":{\"stage\":\"NATIVE\",\"ech\":\"NotEstablished\"}}";
        ctx->ok = false;
    }
}

void CompleteWorker(napi_env env, napi_status status, void *data) {
    auto *ctx = static_cast<AsyncNetWork *>(data);
    napi_value result = nullptr;
    if (status == napi_ok) {
        napi_create_string_utf8(env, ctx->responseJson.c_str(), ctx->responseJson.size(), &result);
        napi_resolve_deferred(env, ctx->deferred, result);
    } else {
        napi_value errMsg = nullptr;
        napi_create_string_utf8(env, "Native async work cancelled or failed", NAPI_AUTO_LENGTH, &errMsg);
        napi_value errObj = nullptr;
        napi_create_error(env, nullptr, errMsg, &errObj);
        napi_reject_deferred(env, ctx->deferred, errObj);
    }
    napi_delete_async_work(env, ctx->work);
    delete ctx;
}

napi_value DispatchAsync(napi_env env, napi_callback_info info, OpKind kind, const char *resourceLabel) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    std::string input;
    if (argc < 1 || !ReadUtf8Arg(env, args[0], input)) {
        napi_throw_type_error(env, nullptr, "Expected a JSON string argument");
        return nullptr;
    }

    auto *ctx = new AsyncNetWork();
    ctx->kind = kind;
    ctx->requestJson = std::move(input);

    napi_value promise = nullptr;
    if (napi_create_promise(env, &ctx->deferred, &promise) != napi_ok) {
        delete ctx;
        napi_throw_error(env, nullptr, "Failed to create promise");
        return nullptr;
    }

    napi_value resourceName = nullptr;
    napi_create_string_utf8(env, resourceLabel, NAPI_AUTO_LENGTH, &resourceName);

    if (napi_create_async_work(
            env,
            nullptr,
            resourceName,
            ExecuteWorker,
            CompleteWorker,
            ctx,
            &ctx->work) != napi_ok) {
        delete ctx;
        napi_throw_error(env, nullptr, "Failed to create async work");
        return nullptr;
    }

    if (napi_queue_async_work(env, ctx->work) != napi_ok) {
        napi_delete_async_work(env, ctx->work);
        delete ctx;
        napi_throw_error(env, nullptr, "Failed to queue async work");
        return nullptr;
    }

    return promise;
}

napi_value ExecuteRequest(napi_env env, napi_callback_info info) {
    return DispatchAsync(env, info, OpKind::ExecuteRequest, "nodyssey_execute_request");
}

napi_value DohLookup(napi_env env, napi_callback_info info) {
    return DispatchAsync(env, info, OpKind::DohLookup, "nodyssey_doh_lookup");
}

napi_value IsAvailable(napi_env env, napi_callback_info /*info*/) {
    napi_value result = nullptr;
    napi_get_boolean(env, true, &result);
    return result;
}

EXTERN_C_START
static napi_value Init(napi_env env, napi_value exports) {
    napi_property_descriptor desc[] = {
        {"executeRequest", nullptr, ExecuteRequest, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"dohLookup", nullptr, DohLookup, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"isAvailable", nullptr, IsAvailable, nullptr, nullptr, nullptr, napi_default, nullptr}
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    return exports;
}
EXTERN_C_END

static napi_module nodysseyNetModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "nodyssey_net",
    .nm_priv = nullptr,
    .reserved = {0},
};

} // namespace

extern "C" __attribute__((constructor)) void RegisterNodysseyNetModule(void) {
    napi_module_register(&nodysseyNetModule);
}
