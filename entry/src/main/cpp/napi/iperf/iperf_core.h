#ifndef IPERF_CORE_H
#define IPERF_CORE_H

#include <string>
#include <vector>
#include <thread>
#include <atomic>
#include <functional>
#include <cstdint>

namespace iperf {

struct TestConfig {
    std::string serverAddress;
    uint16_t serverPort = 5201;
    int duration = 10;
    int numStreams = 1;
    int bufferLen = 1450;
    int omitSeconds = 1;
    bool reverse = false;
    bool useUdp = false;
    int udpBandwidth = 100; // Mbps
};

struct StreamResult {
    int64_t bytesTransferred = 0;
    double bandwidthMbps = 0.0;
    double jitterMs = 0.0;
    double packetLossPercent = 0.0;
    uint64_t packetsTransferred = 0;
    uint64_t packetsLost = 0;
};

struct TestResult {
    bool success = false;
    std::string errorMessage;
    std::vector<StreamResult> streamResults;
    double totalBandwidthMbps = 0.0;
    double totalJitterMs = 0.0;
    double totalLossPercent = 0.0;
    int64_t totalBytes = 0;
    double totalDuration = 0.0;
};

enum class TestState {
    IDLE,
    CONNECTING,
    RUNNING,
    COMPLETED,
    ERROR
};

class IperfCore {
public:
    IperfCore();
    ~IperfCore();

    using ProgressCallback = std::function<void(double instantMbps, double totalMbps, int elapsed)>;
    using ResultCallback = std::function<void(const TestResult&)>;

    void setConfig(const TestConfig& config);
    const TestConfig& getConfig() const { return config_; }

    void start();
    void stop();
    TestState getState() const { return state_; }
    TestResult getResult() const { return result_; }

    void setProgressCallback(ProgressCallback cb) { progressCb_ = cb; }
    void setResultCallback(ResultCallback cb) { resultCb_ = cb; }

private:
    TestConfig config_;
    std::atomic<TestState> state_{TestState::IDLE};
    std::thread workerThread_;
    TestResult result_;
    ProgressCallback progressCb_;
    ResultCallback resultCb_;

    void workerFunc();
    bool connectControl(int& controlFd);
    std::string generateCookie();
    bool sendJson(int fd, const std::string& json);
    std::string recvJson(int fd);
    bool negotiate(int controlFd, std::string& cookie, int& dataPort);
    void runTcpTest(int controlFd, const std::string& cookie, int dataPort);
    void runUdpTest(int controlFd, const std::string& cookie, int dataPort);
    int createDataConnection(int port);
    static uint64_t getTimeMs();
};

} // namespace iperf

#endif
