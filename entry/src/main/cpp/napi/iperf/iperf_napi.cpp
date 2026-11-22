#include "napi/native_api.h"
#include "iperf_core.h"
#include <map>
#include <mutex>
#include <cstring>

struct IperfInstance {
    iperf::IperfCore* core;
    std::mutex mutex;
    double lastInstantMbps{0.0};
    double lastTotalMbps{0.0};
    int lastElapsed{0};
    bool hasResult{false};
    iperf::TestResult result;
    bool progressUpdated{false};
};

static std::map<std::string, IperfInstance*> g_instances;
static std::mutex g_instancesMutex;
static int g_nextId = 1;

static std::string makeInstanceId() {
    std::lock_guard<std::mutex> lock(g_instancesMutex);
    return "iperf_" + std::to_string(g_nextId++);
}

static IperfInstance* getInstance(const std::string& id) {
    std::lock_guard<std::mutex> lock(g_instancesMutex);
    auto it = g_instances.find(id);
    return (it != g_instances.end()) ? it->second : nullptr;
}

static void removeInstance(const std::string& id) {
    std::lock_guard<std::mutex> lock(g_instancesMutex);
    auto it = g_instances.find(id);
    if (it != g_instances.end()) {
        delete it->second->core;
        delete it->second;
        g_instances.erase(it);
    }
}

static napi_value IperfCreateInstance(napi_env env, napi_callback_info info) {
    std::string id = makeInstanceId();
    auto* inst = new IperfInstance();
    inst->core = new iperf::IperfCore();

    auto weakInst = inst;
    inst->core->setProgressCallback([weakInst](double instantMbps, double totalMbps, int elapsed) {
        auto* p = weakInst;
        if (!p) return;
        std::lock_guard<std::mutex> lock(p->mutex);
        p->lastInstantMbps = instantMbps;
        p->lastTotalMbps = totalMbps;
        p->lastElapsed = elapsed;
        p->progressUpdated = true;
    });

    inst->core->setResultCallback([weakInst](const iperf::TestResult& result) {
        auto* p = weakInst;
        if (!p) return;
        std::lock_guard<std::mutex> lock(p->mutex);
        p->result = result;
        p->hasResult = true;
    });

    {
        std::lock_guard<std::mutex> lock(g_instancesMutex);
        g_instances[id] = inst;
    }

    napi_value result;
    napi_create_string_utf8(env, id.c_str(), id.size(), &result);
    return result;
}

static napi_value IperfDestroyInstance(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value argv[1];
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);

    char buf[64];
    size_t len;
    napi_get_value_string_utf8(env, argv[0], buf, sizeof(buf), &len);
    removeInstance(std::string(buf, len));
    return nullptr;
}

struct ConfigParseResult {
    bool ok{false};
    iperf::TestConfig config;
};

static ConfigParseResult parseConfig(napi_env env, napi_value obj) {
    ConfigParseResult result;
    napi_value val;

    auto getStr = [&](const char* key, char* buf, size_t bufSize) -> bool {
        if (napi_get_named_property(env, obj, key, &val) != napi_ok) return false;
        size_t len;
        return napi_get_value_string_utf8(env, val, buf, bufSize, &len) == napi_ok;
    };

    auto getInt = [&](const char* key, int& out) -> bool {
        if (napi_get_named_property(env, obj, key, &val) != napi_ok) return false;
        return napi_get_value_int32(env, val, &out) == napi_ok;
    };

    auto getBool = [&](const char* key, bool& out) -> bool {
        if (napi_get_named_property(env, obj, key, &val) != napi_ok) return false;
        return napi_get_value_bool(env, val, &out) == napi_ok;
    };

    char serverAddr[256];
    if (!getStr("serverAddress", serverAddr, sizeof(serverAddr))) return result;
    result.config.serverAddress = serverAddr;

    int port;
    if (getInt("serverPort", port)) result.config.serverPort = static_cast<uint16_t>(port);
    if (getInt("duration", port)) result.config.duration = port;
    if (getInt("numStreams", port)) result.config.numStreams = port;
    if (getInt("bufferLen", port)) result.config.bufferLen = port;
    if (getInt("omitSeconds", port)) result.config.omitSeconds = port;
    if (getInt("udpBandwidth", port)) result.config.udpBandwidth = port;

    bool flag;
    if (getBool("reverse", flag)) result.config.reverse = flag;
    if (getBool("useUdp", flag)) result.config.useUdp = flag;

    result.ok = true;
    return result;
}

static napi_value IperfStartTest(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value argv[2];
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);

    if (argc < 2) {
        napi_throw_error(env, nullptr, "Expected 2 arguments: instanceId, config");
        return nullptr;
    }

    char buf[64];
    size_t len;
    napi_get_value_string_utf8(env, argv[0], buf, sizeof(buf), &len);
    std::string id(buf, len);

    auto* inst = getInstance(id);
    if (!inst) {
        napi_throw_error(env, nullptr, "Invalid instance");
        return nullptr;
    }

    auto parseResult = parseConfig(env, argv[1]);
    if (!parseResult.ok) {
        napi_throw_error(env, nullptr, "Invalid config object");
        return nullptr;
    }

    {
        std::lock_guard<std::mutex> lock(inst->mutex);
        inst->hasResult = false;
        inst->progressUpdated = false;
        inst->lastInstantMbps = 0;
        inst->lastTotalMbps = 0;
        inst->lastElapsed = 0;
    }

    inst->core->setConfig(parseResult.config);
    inst->core->start();

    napi_value result;
    napi_get_undefined(env, &result);
    return result;
}

static napi_value IperfStopTest(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value argv[1];
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);

    char buf[64];
    size_t len;
    napi_get_value_string_utf8(env, argv[0], buf, sizeof(buf), &len);
    std::string id(buf, len);

    auto* inst = getInstance(id);
    if (inst) inst->core->stop();
    return nullptr;
}

static napi_value IperfGetState(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value argv[1];
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);

    char buf[64];
    size_t len;
    napi_get_value_string_utf8(env, argv[0], buf, sizeof(buf), &len);
    std::string id(buf, len);

    auto* inst = getInstance(id);
    if (!inst) {
        napi_throw_error(env, nullptr, "Invalid instance");
        return nullptr;
    }

    int state = static_cast<int>(inst->core->getState());
    napi_value result;
    napi_create_int32(env, state, &result);
    return result;
}

static napi_value IperfGetProgress(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value argv[1];
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);

    char buf[64];
    size_t len;
    napi_get_value_string_utf8(env, argv[0], buf, sizeof(buf), &len);
    std::string id(buf, len);

    auto* inst = getInstance(id);
    if (!inst) {
        napi_throw_error(env, nullptr, "Invalid instance");
        return nullptr;
    }

    napi_value result;
    napi_create_object(env, &result);

    std::lock_guard<std::mutex> lock(inst->mutex);

    napi_value val;
    napi_create_double(env, inst->lastInstantMbps, &val);
    napi_set_named_property(env, result, "instantMbps", val);

    napi_create_double(env, inst->lastTotalMbps, &val);
    napi_set_named_property(env, result, "totalMbps", val);

    napi_create_int32(env, inst->lastElapsed, &val);
    napi_set_named_property(env, result, "elapsed", val);

    napi_get_boolean(env, inst->progressUpdated, &val);
    napi_set_named_property(env, result, "updated", val);
    inst->progressUpdated = false;

    return result;
}

static napi_value IperfGetResult(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value argv[1];
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);

    char buf[64];
    size_t len;
    napi_get_value_string_utf8(env, argv[0], buf, sizeof(buf), &len);
    std::string id(buf, len);

    auto* inst = getInstance(id);
    if (!inst) {
        napi_throw_error(env, nullptr, "Invalid instance");
        return nullptr;
    }

    napi_value result;
    napi_create_object(env, &result);

    std::lock_guard<std::mutex> lock(inst->mutex);

    napi_value val;
    napi_get_boolean(env, inst->result.success, &val);
    napi_set_named_property(env, result, "success", val);

    napi_create_string_utf8(env, inst->result.errorMessage.c_str(), inst->result.errorMessage.size(), &val);
    napi_set_named_property(env, result, "errorMessage", val);

    napi_create_double(env, inst->result.totalBandwidthMbps, &val);
    napi_set_named_property(env, result, "totalBandwidthMbps", val);

    napi_create_double(env, inst->result.totalJitterMs, &val);
    napi_set_named_property(env, result, "totalJitterMs", val);

    napi_create_double(env, inst->result.totalLossPercent, &val);
    napi_set_named_property(env, result, "totalLossPercent", val);

    napi_create_int64(env, static_cast<int64_t>(inst->result.totalBytes), &val);
    napi_set_named_property(env, result, "totalBytes", val);

    napi_create_double(env, inst->result.totalDuration, &val);
    napi_set_named_property(env, result, "totalDuration", val);

    bool hasRes = inst->hasResult;
    napi_get_boolean(env, hasRes, &val);
    napi_set_named_property(env, result, "hasResult", val);

    // the web app stores jitter, lost packets and received packets from
    // iperf3's JSON sum; sum them over the streams here
    double lostPackets = 0.0;
    double packetsReceived = 0.0;
    for (size_t i = 0; i < inst->result.streamResults.size(); i++) {
        lostPackets += static_cast<double>(inst->result.streamResults[i].packetsLost);
        packetsReceived += static_cast<double>(inst->result.streamResults[i].packetsTransferred);
    }
    napi_create_double(env, lostPackets, &val);
    napi_set_named_property(env, result, "lostPackets", val);
    napi_create_double(env, packetsReceived, &val);
    napi_set_named_property(env, result, "packetsReceived", val);

    napi_value streams;
    napi_create_array(env, &streams);
    for (size_t i = 0; i < inst->result.streamResults.size(); i++) {
        napi_value sr;
        napi_create_object(env, &sr);

        napi_create_int64(env, static_cast<int64_t>(inst->result.streamResults[i].bytesTransferred), &val);
        napi_set_named_property(env, sr, "bytesTransferred", val);

        napi_create_double(env, inst->result.streamResults[i].bandwidthMbps, &val);
        napi_set_named_property(env, sr, "bandwidthMbps", val);

        napi_create_double(env, inst->result.streamResults[i].jitterMs, &val);
        napi_set_named_property(env, sr, "jitterMs", val);

        napi_create_double(env, inst->result.streamResults[i].packetLossPercent, &val);
        napi_set_named_property(env, sr, "packetLossPercent", val);

        napi_set_element(env, streams, static_cast<int32_t>(i), sr);
    }
    napi_set_named_property(env, result, "streamResults", streams);

    return result;
}

EXTERN_C_START
static napi_value Init(napi_env env, napi_value exports) {
    napi_property_descriptor desc[] = {
        { "createInstance", nullptr, IperfCreateInstance, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "destroyInstance", nullptr, IperfDestroyInstance, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "startTest", nullptr, IperfStartTest, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "stopTest", nullptr, IperfStopTest, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "getState", nullptr, IperfGetState, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "getProgress", nullptr, IperfGetProgress, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "getResult", nullptr, IperfGetResult, nullptr, nullptr, nullptr, napi_default, nullptr },
    };

    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    return exports;
}
EXTERN_C_END

static napi_module iperfModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "iperf_napi",
    .nm_priv = nullptr,
    .reserved = { 0 },
};

extern "C" __attribute__((constructor)) void RegisterIperfModule(void) {
    napi_module_register(&iperfModule);
}
