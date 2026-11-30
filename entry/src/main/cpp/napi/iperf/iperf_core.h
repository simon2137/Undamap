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
    int bufferLen = 128000;
    int omitSeconds = 0;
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

/**
 * A client for the iperf3 control protocol.
 *
 * The protocol is not documented in the source tree; it was recovered from a
 * real iperf3 3.1.3 talking to the same server and is reproduced here exactly:
 *
 *   control: "host.sec.usec.rand\0"  (COOKIE_SIZE bytes, fixed length read!)
 *             <- 0x09 PARAM_EXCHANGE
 *            uint32 BE length + JSON parameters
 *             <- 0x0a CREATE_STREAMS
 *   data   : same greeting on every stream connection, then bulk bytes
 *             (a TCP server sends nothing back; a reverse test sends data)
 *   control: 0x04 TEST_END
 *             <- 0x01, 0x02, 0x0d EXCHANGE_RESULTS
 *            uint32 BE length + JSON client results
 *             <- uint32 BE length + JSON server results
 *             <- 0x0e DISPLAY_RESULTS
 *            0x10 IPERF_DONE
 *
 * A UDP test has no data TCP connection at all: the datagrams go straight to
 * the server port after a 4-byte handshake (0x15cd5b07 out, "6789" back), and
 * each datagram starts with a 12-byte header of seconds, microseconds and a
 * sequence number. The server reports jitter in seconds and lost datagrams as
 * "errors" in its result JSON.
 */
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
    /**
     * Data streams kept open until the result exchange is finished. iperf3
     * closes them after IPERF_DONE; closing them at the end of the transfer
     * makes the server see a stream that vanished mid-test, which then breaks
     * the next test's control exchange.
     */
    std::vector<int> openDataFds_;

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
