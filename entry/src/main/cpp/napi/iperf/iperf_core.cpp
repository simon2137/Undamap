#include "iperf_core.h"
#include "iperf_json.h"

#include <cstring>
#include <sstream>
#include <random>
#include <chrono>

#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
#pragma comment(lib, "ws2_32.lib")
#else
#include <sys/socket.h>
#include <sys/select.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <arpa/inet.h>
#include <unistd.h>
#include <fcntl.h>
#include <netdb.h>
#define SOCKET_ERROR (-1)
#define INVALID_SOCKET (-1)
#endif

namespace iperf {

#ifdef _WIN32
typedef SOCKET socket_t;
#else
typedef int socket_t;
#define INVALID_SOCKET (-1)
#define SOCKET_ERROR (-1)
#endif

static const int CONTROL_PORT = 5201;
static const int DEFAULT_BUF_LEN = 1450;

IperfCore::IperfCore() {}
IperfCore::~IperfCore() { stop(); }

void IperfCore::setConfig(const TestConfig& config) {
    config_ = config;
}

std::string IperfCore::generateCookie() {
    static const char chars[] = "abcdefghijklmnopqrstuvwxyz0123456789";
    std::random_device rd;
    std::mt19937 gen(rd());
    std::uniform_int_distribution<> dist(0, sizeof(chars) - 2);

    std::string cookie;
    cookie.reserve(36);
    for (int i = 0; i < 36; i++) {
        cookie += chars[dist(gen)];
    }
    return cookie;
}

void IperfCore::start() {
    if (state_ != TestState::IDLE) return;
    state_ = TestState::CONNECTING;
    if (workerThread_.joinable()) workerThread_.join();
    workerThread_ = std::thread(&IperfCore::workerFunc, this);
}

void IperfCore::stop() {
    state_ = TestState::IDLE;
    if (workerThread_.joinable()) workerThread_.join();
}

uint64_t IperfCore::getTimeMs() {
    return std::chrono::duration_cast<std::chrono::milliseconds>(
        std::chrono::steady_clock::now().time_since_epoch()
    ).count();
}

bool IperfCore::sendJson(int fd, const std::string& json) {
    uint32_t len = static_cast<uint32_t>(json.size());
    uint32_t netLen = htonl(len);

    if (::send(fd, reinterpret_cast<char*>(&netLen), 4, 0) != 4) return false;
    size_t sent = 0;
    while (sent < json.size()) {
        int n = ::send(fd, json.c_str() + sent, static_cast<int>(json.size() - sent), 0);
        if (n <= 0) return false;
        sent += n;
    }
    return true;
}

std::string IperfCore::recvJson(int fd) {
    uint32_t netLen = 0;
    size_t received = 0;
    while (received < 4) {
        int n = ::recv(fd, reinterpret_cast<char*>(&netLen) + received, 4 - received, 0);
        if (n <= 0) return "";
        received += n;
    }
    uint32_t len = ntohl(netLen);
    if (len > 1024 * 1024) return "";

    std::string data(len, '\0');
    received = 0;
    while (received < len) {
        int n = ::recv(fd, &data[received], len - received, 0);
        if (n <= 0) return "";
        received += n;
    }
    return data;
}

bool IperfCore::connectControl(int& controlFd) {
    struct addrinfo hints, *res = nullptr;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;

    std::string portStr = std::to_string(config_.serverPort > 0 ? config_.serverPort : CONTROL_PORT);

    int ret = getaddrinfo(config_.serverAddress.c_str(), portStr.c_str(), &hints, &res);
    if (ret != 0 || !res) return false;

    controlFd = static_cast<int>(::socket(res->ai_family, res->ai_socktype, res->ai_protocol));
    if (controlFd < 0) {
        freeaddrinfo(res);
        return false;
    }

    struct timeval tv;
    tv.tv_sec = 5;
    tv.tv_usec = 0;
    setsockopt(controlFd, SOL_SOCKET, SO_RCVTIMEO, reinterpret_cast<char*>(&tv), sizeof(tv));
    setsockopt(controlFd, SOL_SOCKET, SO_SNDTIMEO, reinterpret_cast<char*>(&tv), sizeof(tv));

    int flag = 1;
    setsockopt(controlFd, IPPROTO_TCP, TCP_NODELAY, reinterpret_cast<char*>(&flag), sizeof(flag));

    ret = ::connect(controlFd, res->ai_addr, static_cast<int>(res->ai_addrlen));
    freeaddrinfo(res);

    if (ret != 0) {
#ifdef _WIN32
        closesocket(controlFd);
#else
        close(controlFd);
#endif
        controlFd = -1;
        return false;
    }
    return true;
}

bool IperfCore::negotiate(int controlFd, std::string& cookie, int& dataPort) {
    cookie = generateCookie();

    JsonValue params;
    params["cookie"] = JsonValue(cookie);
    params["tcp"] = JsonValue(!config_.useUdp);
    if (config_.useUdp) {
        params["udp"] = JsonValue(true);
        params["udp_rate"] = JsonValue(static_cast<int64_t>(config_.udpBandwidth));
    }
    params["omit"] = JsonValue(static_cast<int64_t>(config_.omitSeconds));
    params["time"] = JsonValue(static_cast<int64_t>(config_.duration));
    params["parallel"] = JsonValue(static_cast<int64_t>(config_.numStreams));
    params["len"] = JsonValue(static_cast<int64_t>(config_.bufferLen));
    params["reverse"] = JsonValue(config_.reverse);
    params["client_version"] = JsonValue("3.17.1");

    std::string jsonStr = params.serialize();
    if (!sendJson(controlFd, jsonStr)) return false;

    std::string response = recvJson(controlFd);
    if (response.empty()) return false;

    JsonValue resp = JsonValue::parse(response);
    if (resp.has("error")) return false;

    dataPort = CONTROL_PORT;
    if (resp.has("tcp_port")) {
        dataPort = static_cast<int>(resp["tcp_port"].asInt());
    } else if (resp.has("udp_port")) {
        dataPort = static_cast<int>(resp["udp_port"].asInt());
    }

    return true;
}

int IperfCore::createDataConnection(int port) {
    socket_t fd = ::socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return -1;

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons(static_cast<uint16_t>(port));

    struct addrinfo hints, *res = nullptr;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;

    std::string portStr = std::to_string(port);
    if (getaddrinfo(config_.serverAddress.c_str(), portStr.c_str(), &hints, &res) != 0) {
#ifdef _WIN32
        closesocket(fd);
#else
        close(fd);
#endif
        return -1;
    }

    if (::connect(fd, res->ai_addr, static_cast<int>(res->ai_addrlen)) != 0) {
        freeaddrinfo(res);
#ifdef _WIN32
        closesocket(fd);
#else
        close(fd);
#endif
        return -1;
    }
    freeaddrinfo(res);

    int flag = 1;
    setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, reinterpret_cast<char*>(&flag), sizeof(flag));

    int bufSize = config_.bufferLen * 1024;
    setsockopt(fd, SOL_SOCKET, SO_SNDBUF, reinterpret_cast<char*>(&bufSize), sizeof(bufSize));
    setsockopt(fd, SOL_SOCKET, SO_RCVBUF, reinterpret_cast<char*>(&bufSize), sizeof(bufSize));

    return static_cast<int>(fd);
}

void IperfCore::runTcpTest(int controlFd, const std::string& cookie, int dataPort) {
    result_ = TestResult();
    result_.success = false;

    std::vector<socket_t> dataFds;
    std::vector<StreamResult> streamResults(config_.numStreams);

    for (int i = 0; i < config_.numStreams; i++) {
        int fd = createDataConnection(dataPort);
        if (fd < 0) {
            result_.errorMessage = "Failed to connect data stream " + std::to_string(i);
            goto cleanup;
        }
        dataFds.push_back(fd);
    }

    state_ = TestState::RUNNING;

    {
        int bufSize = config_.bufferLen * 1024;
        if (bufSize < 1024) bufSize = 1024;
        std::vector<char> buffer(bufSize, 'A');

        uint64_t startTime = getTimeMs();
        uint64_t lastReport = startTime;
        int elapsed = 0;
        int lastElapsed = 0;
        int64_t lastBytes = 0;

        uint64_t omitEnd = startTime + static_cast<uint64_t>(config_.omitSeconds) * 1000;
        uint64_t testEnd = startTime + static_cast<uint64_t>(config_.duration) * 1000;

        if (config_.reverse) {
            std::vector<char> recvBuf(65536);
            while (state_ == TestState::RUNNING && getTimeMs() < testEnd) {
                for (size_t s = 0; s < dataFds.size(); s++) {
                    fd_set readSet;
                    FD_ZERO(&readSet);
                    FD_SET(dataFds[s], &readSet);

                    struct timeval tv = {0, 100000};
                    int sel = select(dataFds[s] + 1, &readSet, nullptr, nullptr, &tv);
                    if (sel > 0 && FD_ISSET(dataFds[s], &readSet)) {
                        int n = ::recv(dataFds[s], recvBuf.data(), static_cast<int>(recvBuf.size()), 0);
                        if (n > 0) {
                            uint64_t now = getTimeMs();
                            if (now >= omitEnd) {
                                streamResults[s].bytesTransferred += n;
                            }
                        } else if (n == 0) {
                            goto cleanup;
                        }
                    }
                }

                uint64_t now = getTimeMs();
                elapsed = static_cast<int>((now - startTime) / 1000);
                if (elapsed > lastElapsed) {
                    lastElapsed = elapsed;
                    int64_t totalBytes = 0;
                    for (auto& sr : streamResults) totalBytes += sr.bytesTransferred;
                    double instantMbps = (totalBytes - lastBytes) * 8.0 / 1000.0 / 1000.0;
                    double totalMbps = totalBytes * 8.0 / 1000.0 / 1000.0 / std::max(1, elapsed);
                    lastBytes = totalBytes;

                    if (progressCb_ && now >= omitEnd) {
                        progressCb_(instantMbps, totalMbps, elapsed - config_.omitSeconds);
                    }
                }
            }
        } else {
            while (state_ == TestState::RUNNING && getTimeMs() < testEnd) {
                for (size_t s = 0; s < dataFds.size(); s++) {
                    int n = ::send(dataFds[s], buffer.data(), static_cast<int>(buffer.size()), 0);
                    if (n > 0) {
                        uint64_t now = getTimeMs();
                        if (now >= omitEnd) {
                            streamResults[s].bytesTransferred += n;
                        }
                    } else if (n == 0) {
                        goto cleanup;
                    } else {
                        if (state_ != TestState::RUNNING) goto cleanup;
                    }
                }

                uint64_t now = getTimeMs();
                elapsed = static_cast<int>((now - startTime) / 1000);
                if (elapsed > lastElapsed) {
                    lastElapsed = elapsed;
                    int64_t totalBytes = 0;
                    for (auto& sr : streamResults) totalBytes += sr.bytesTransferred;
                    double instantMbps = (totalBytes - lastBytes) * 8.0 / 1000.0 / 1000.0;
                    double totalMbps = totalBytes * 8.0 / 1000.0 / 1000.0 / std::max(1, elapsed);
                    lastBytes = totalBytes;

                    if (progressCb_ && now >= omitEnd) {
                        progressCb_(instantMbps, totalMbps, elapsed - config_.omitSeconds);
                    }
                }
            }
        }

        uint64_t endTime = getTimeMs();
        double actualDuration = (endTime - startTime) / 1000.0;

        int64_t totalBytes = 0;
        for (size_t s = 0; s < streamResults.size(); s++) {
            streamResults[s].bandwidthMbps = streamResults[s].bytesTransferred * 8.0 / 1000.0 / 1000.0 / std::max(actualDuration - config_.omitSeconds, 0.1);
            if (config_.omitSeconds > 0 && actualDuration > config_.omitSeconds) {
                streamResults[s].bandwidthMbps = streamResults[s].bytesTransferred * 8.0 / 1000.0 / 1000.0 / (actualDuration - config_.omitSeconds);
            }
            totalBytes += streamResults[s].bytesTransferred;
        }

        result_.totalBytes = totalBytes;
        result_.totalDuration = actualDuration;
        if (config_.omitSeconds > 0 && actualDuration > config_.omitSeconds) {
            result_.totalBandwidthMbps = totalBytes * 8.0 / 1000.0 / 1000.0 / (actualDuration - config_.omitSeconds);
        } else {
            result_.totalBandwidthMbps = totalBytes * 8.0 / 1000.0 / 1000.0 / std::max(actualDuration, 0.1);
        }
        result_.streamResults = streamResults;
    }

    result_.success = true;
    state_ = TestState::COMPLETED;

    if (resultCb_) resultCb_(result_);

cleanup:
    for (auto fd : dataFds) {
#ifdef _WIN32
        closesocket(fd);
#else
        close(fd);
#endif
    }

    if (!result_.success && state_ != TestState::IDLE) {
        state_ = TestState::ERROR;
        if (resultCb_) resultCb_(result_);
    }
}

void IperfCore::runUdpTest(int controlFd, const std::string& cookie, int dataPort) {
    result_ = TestResult();
    result_.success = false;

    std::vector<socket_t> dataFds;
    std::vector<StreamResult> streamResults(config_.numStreams);

    for (int i = 0; i < config_.numStreams; i++) {
        socket_t fd = ::socket(AF_INET, SOCK_DGRAM, 0);
        if (fd < 0) {
            result_.errorMessage = "Failed to create UDP socket";
            goto cleanup;
        }

        struct sockaddr_in addr;
        memset(&addr, 0, sizeof(addr));
        addr.sin_family = AF_INET;
        addr.sin_port = htons(static_cast<uint16_t>(dataPort));

        struct addrinfo hints, *res = nullptr;
        memset(&hints, 0, sizeof(hints));
        hints.ai_family = AF_UNSPEC;
        hints.ai_socktype = SOCK_DGRAM;

        std::string portStr = std::to_string(dataPort + i);
        if (getaddrinfo(config_.serverAddress.c_str(), portStr.c_str(), &hints, &res) != 0) {
#ifdef _WIN32
            closesocket(fd);
#else
            close(fd);
#endif
            result_.errorMessage = "Failed to resolve for UDP stream " + std::to_string(i);
            goto cleanup;
        }

        if (::connect(fd, res->ai_addr, static_cast<int>(res->ai_addrlen)) != 0) {
            freeaddrinfo(res);
#ifdef _WIN32
            closesocket(fd);
#else
            close(fd);
#endif
            result_.errorMessage = "Failed to connect UDP stream " + std::to_string(i);
            goto cleanup;
        }
        freeaddrinfo(res);
        dataFds.push_back(static_cast<int>(fd));
    }

    state_ = TestState::RUNNING;

    {
        int payloadSize = config_.bufferLen > 0 ? config_.bufferLen : DEFAULT_BUF_LEN;
        int packetSize = payloadSize + 12;
        std::vector<char> buffer(packetSize, 'B');

        int udpRateBps = config_.udpBandwidth * 1000 * 1000 / 8;
        int packetsPerSec = udpRateBps / std::max(packetSize, 1);
        if (packetsPerSec < 1) packetsPerSec = 1;
        long intervalUs = 1000000 / packetsPerSec;

        uint64_t startTime = getTimeMs();
        uint64_t omitEnd = startTime + static_cast<uint64_t>(config_.omitSeconds) * 1000;
        uint64_t testEnd = startTime + static_cast<uint64_t>(config_.duration) * 1000;
        uint64_t lastReport = startTime;
        int lastElapsed = 0;
        int64_t lastBytes = 0;
        uint32_t packetSeq = 0;

        auto* header = reinterpret_cast<uint32_t*>(buffer.data());
        uint64_t* tsField = reinterpret_cast<uint64_t*>(buffer.data() + 4);

        while (state_ == TestState::RUNNING && getTimeMs() < testEnd) {
            for (size_t s = 0; s < dataFds.size(); s++) {
                packetSeq++;
                header[0] = htonl(packetSeq);
                header[1] = htonl(static_cast<uint32_t>(s));
                uint64_t now = getTimeMs();
                tsField[0] = now;

                int n = ::send(dataFds[s], buffer.data(), packetSize, 0);
                if (n > 0) {
                    if (now >= omitEnd) {
                        streamResults[s].bytesTransferred += n;
                        streamResults[s].packetsTransferred++;
                    }
                }
            }

            uint64_t now = getTimeMs();
            int elapsed = static_cast<int>((now - startTime) / 1000);
            if (elapsed > lastElapsed) {
                lastElapsed = elapsed;
                int64_t totalBytes = 0;
                for (auto& sr : streamResults) totalBytes += sr.bytesTransferred;
                double instantMbps = (totalBytes - lastBytes) * 8.0 / 1000.0 / 1000.0;
                lastBytes = totalBytes;

                if (progressCb_ && now >= omitEnd) {
                    double totalMbps = (totalBytes) * 8.0 / 1000.0 / 1000.0 / std::max(1, elapsed - config_.omitSeconds);
                    progressCb_(instantMbps, totalMbps, elapsed - config_.omitSeconds);
                }
            }

            if (intervalUs > 0) {
                std::this_thread::sleep_for(std::chrono::microseconds(intervalUs));
            }
        }

        uint64_t endTime = getTimeMs();
        double actualDuration = (endTime - startTime) / 1000.0;

        int64_t totalBytes = 0;
        uint64_t totalPackets = 0;
        for (size_t s = 0; s < streamResults.size(); s++) {
            double effectiveDuration = std::max(actualDuration - config_.omitSeconds, 0.1);
            streamResults[s].bandwidthMbps = streamResults[s].bytesTransferred * 8.0 / 1000.0 / 1000.0 / effectiveDuration;
            totalBytes += streamResults[s].bytesTransferred;
            totalPackets += streamResults[s].packetsTransferred;
        }

        result_.totalBytes = totalBytes;
        result_.totalDuration = actualDuration;
        double effectiveDuration = std::max(actualDuration - config_.omitSeconds, 0.1);
        result_.totalBandwidthMbps = totalBytes * 8.0 / 1000.0 / 1000.0 / effectiveDuration;
        result_.streamResults = streamResults;
    }

    result_.success = true;
    state_ = TestState::COMPLETED;
    if (resultCb_) resultCb_(result_);

cleanup:
    for (auto fd : dataFds) {
#ifdef _WIN32
        closesocket(fd);
#else
        close(fd);
#endif
    }
}

void IperfCore::workerFunc() {
    result_ = TestResult();

    socket_t controlFd = INVALID_SOCKET;
    std::string cookie;
    int dataPort = CONTROL_PORT;

    if (!connectControl(controlFd)) {
        result_.errorMessage = "Failed to connect to server";
        state_ = TestState::ERROR;
        if (resultCb_) resultCb_(result_);
        return;
    }

    if (!negotiate(controlFd, cookie, dataPort)) {
#ifdef _WIN32
        closesocket(controlFd);
#else
        close(controlFd);
#endif
        result_.errorMessage = "Parameter negotiation failed";
        state_ = TestState::ERROR;
        if (resultCb_) resultCb_(result_);
        return;
    }

    if (config_.useUdp) {
        runUdpTest(controlFd, cookie, dataPort);
    } else {
        runTcpTest(controlFd, cookie, dataPort);
    }

    if (controlFd != INVALID_SOCKET) {
        JsonValue endMsg;
        endMsg["cookie"] = JsonValue(cookie);
        std::string endStr = endMsg.serialize();
        sendJson(controlFd, endStr);

        std::string resultJson = recvJson(controlFd);

#ifdef _WIN32
        closesocket(controlFd);
#else
        close(controlFd);
#endif
    }

    if (state_ != TestState::ERROR && state_ != TestState::COMPLETED) {
        state_ = TestState::COMPLETED;
    }
}

} // namespace iperf
