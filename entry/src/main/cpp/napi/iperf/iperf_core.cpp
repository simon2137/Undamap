#include "iperf_core.h"
#include "iperf_json.h"

#include <cstring>
#include <cstdio>
#include <sstream>
#include <random>
#include <chrono>
#include <algorithm>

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
#endif

namespace iperf {

#ifdef _WIN32
typedef SOCKET socket_t;
#else
typedef int socket_t;
#endif

/**
 * The errno of the last failed send/recv, so a failure can say WHY it failed.
 * A read that times out and a read the peer closed both surface as "no byte",
 * and the two need different fixes; without this the message cannot tell them
 * apart. thread_local because every test runs on its own worker thread.
 */
static thread_local int g_lastSocketError = 0;

static std::string socketErrorText() {
#ifdef _WIN32
    int code = g_lastSocketError != 0 ? g_lastSocketError : WSAGetLastError();
    return "wsa " + std::to_string(code);
#else
    int code = g_lastSocketError != 0 ? g_lastSocketError : errno;
    return std::string(strerror(code)) + " (errno " + std::to_string(code) + ")";
#endif
}

static const int CONTROL_PORT = 5201;

/**
 * iperf3's COOKIE_SIZE. The greeting is NOT a NUL-terminated string that the
 * peer parses: the server does a fixed-size read of exactly this many bytes,
 * so a shorter greeting simply leaves it waiting (which is exactly what made
 * our first attempts time out) and a longer one is split into a second
 * message.
 */
static const size_t COOKIE_SIZE = 37;

/** Protocol state bytes, from iperf_api.h. */
enum ProtocolState {
    TEST_START = 1,
    TEST_RUNNING = 2,
    TEST_END = 4,
    PARAM_EXCHANGE = 9,
    CREATE_STREAMS = 10,
    EXCHANGE_RESULTS = 13,
    DISPLAY_RESULTS = 14,
    IPERF_START = 15,
    IPERF_DONE = 16,
    SERVER_TERMINATE = 17,
    CLIENT_TERMINATE = 18,
    SERVER_ERROR = -2,
};

IperfCore::IperfCore() {}
IperfCore::~IperfCore() { stop(); }

void IperfCore::setConfig(const TestConfig& config) {
    config_ = config;
    if (config_.numStreams < 1) config_.numStreams = 1;
    if (config_.duration < 1) config_.duration = 1;
    // 0 means "not specified": a UDP test cannot run at 0 Mbit/s, and testing
    // at iperf3's 1 Mbit/s default would look like a broken module.
    if (config_.udpBandwidth <= 0) config_.udpBandwidth = 100;
    // The buffer length is the TCP write size and the UDP datagram size at the
    // same time. iperf3's own default is 128 KB for TCP and 1460 for UDP; a
    // 128 KB datagram cannot be sent at all (the UDP limit is 65507 bytes), so
    // a UDP test that inherits the TCP default silently transmits nothing.
    if (config_.useUdp) {
        if (config_.bufferLen < 128 || config_.bufferLen > 65507) config_.bufferLen = 1460;
    } else if (config_.bufferLen < 128) {
        config_.bufferLen = 128000;
    }
}

/**
 * The greeting: "<host>.<sec>.<usec>.<rand>" padded or cut to COOKIE_SIZE-1
 * characters plus a NUL, exactly as iperf3's make_cookie() does.
 */
std::string IperfCore::generateCookie() {
    static std::mt19937 gen(std::random_device{}());
    std::uniform_int_distribution<> dist(0, 0xFFFF);

    auto now = std::chrono::system_clock::now().time_since_epoch();
    long long sec = std::chrono::duration_cast<std::chrono::seconds>(now).count();
    long long usec = std::chrono::duration_cast<std::chrono::microseconds>(now).count() % 1000000;

    char host[64] = "harmony";
#ifdef _WIN32
    DWORD n = sizeof(host) - 1;
    if (GetComputerNameA(host, &n) && n > 0) {
        host[n] = '\0';
    }
#else
    if (gethostname(host, sizeof(host) - 1) != 0) {
        strncpy(host, "harmony", sizeof(host) - 1);
    }
    host[sizeof(host) - 1] = '\0';
#endif

    char tail[64];
    snprintf(tail, sizeof(tail), ".%lld.%lld.%04x", sec, usec, dist(gen));

    std::string body(host);
    // keep room for the tail and the terminating NUL
    size_t room = COOKIE_SIZE - 1 - strlen(tail);
    if (body.size() > room) {
        body = body.substr(0, room);
    }
    body += tail;
    if (body.size() < COOKIE_SIZE - 1) {
        body.append(COOKIE_SIZE - 1 - body.size(), '0');
    }
    body.resize(COOKIE_SIZE - 1);
    body.push_back('\0');
    return body;
}

/** Write every byte, or fail. */
static bool sendAll(int fd, const void* data, size_t len) {
    const char* p = static_cast<const char*>(data);
    size_t sent = 0;
    while (sent < len) {
        int n = ::send(fd, p + sent, static_cast<int>(len - sent), 0);
        if (n <= 0) return false;
        sent += static_cast<size_t>(n);
    }
    return true;
}

/** Read exactly len bytes, or fail. */
static bool recvAll(int fd, void* data, size_t len) {
    char* p = static_cast<char*>(data);
    size_t got = 0;
    g_lastSocketError = 0;
    while (got < len) {
        int n = ::recv(fd, p + got, static_cast<int>(len - got), 0);
        if (n <= 0) {
            if (n < 0) {
#ifdef _WIN32
                g_lastSocketError = WSAGetLastError();
#else
                g_lastSocketError = errno;
#endif
            } else {
                g_lastSocketError = 0;  // an orderly close, not an error
            }
            return false;
        }
        got += static_cast<size_t>(n);
    }
    return true;
}

/** Read one protocol state byte; returns -1 on a closed socket. */
static int recvState(int fd) {
    unsigned char b = 0;
    if (!recvAll(fd, &b, 1)) return -1;
    return static_cast<int>(b);
}

/** Wall-clock microseconds, the stamp iperf3 puts in a UDP datagram header. */
static uint64_t nowMicros() {
    return static_cast<uint64_t>(std::chrono::duration_cast<std::chrono::microseconds>(
        std::chrono::system_clock::now().time_since_epoch()).count());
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
    uint32_t netLen = htonl(static_cast<uint32_t>(json.size()));
    if (!sendAll(fd, &netLen, 4)) return false;
    return sendAll(fd, json.data(), json.size());
}

std::string IperfCore::recvJson(int fd) {
    uint32_t netLen = 0;
    if (!recvAll(fd, &netLen, 4)) return "";
    uint32_t len = ntohl(netLen);
    if (len == 0 || len > 4u * 1024u * 1024u) return "";
    std::string data(len, '\0');
    if (!recvAll(fd, &data[0], len)) return "";
    return data;
}

bool IperfCore::connectControl(int& controlFd) {
    struct addrinfo hints, *res = nullptr;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;

    std::string portStr = std::to_string(config_.serverPort > 0 ? config_.serverPort : CONTROL_PORT);

    if (getaddrinfo(config_.serverAddress.c_str(), portStr.c_str(), &hints, &res) != 0 || !res) {
        return false;
    }

    controlFd = static_cast<int>(::socket(res->ai_family, res->ai_socktype, res->ai_protocol));
    if (controlFd < 0) {
        freeaddrinfo(res);
        return false;
    }

    struct timeval tv;
    tv.tv_sec = 5;
    tv.tv_usec = 0;
    setsockopt(controlFd, SOL_SOCKET, SO_RCVTIMEO, reinterpret_cast<const char*>(&tv), sizeof(tv));
    setsockopt(controlFd, SOL_SOCKET, SO_SNDTIMEO, reinterpret_cast<const char*>(&tv), sizeof(tv));

    int flag = 1;
    setsockopt(controlFd, IPPROTO_TCP, TCP_NODELAY, reinterpret_cast<const char*>(&flag), sizeof(flag));

    int ret = ::connect(controlFd, res->ai_addr, static_cast<int>(res->ai_addrlen));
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

/**
 * The parameter exchange. The greeting goes first: without it the server never
 * gets out of its initial fixed-size read, which is why every earlier attempt
 * failed with "Parameter negotiation failed" (the response never arrived).
 */
bool IperfCore::negotiate(int controlFd, std::string& cookie, int& dataPort) {
    cookie = generateCookie();
    if (!sendAll(controlFd, cookie.data(), cookie.size())) {
        result_.errorMessage = "The server closed the control connection while the greeting was sent (" +
                               socketErrorText() + ")";
        return false;
    }

    int state = recvState(controlFd);
    if (state != PARAM_EXCHANGE) {
        // -1 covers three very different situations, and the message has to say
        // which one it is: the peer closed, the read timed out, or the server
        // answered with something unexpected.
        if (state < 0) {
            result_.errorMessage = "The server did not accept the greeting (state -1: " +
                                   socketErrorText() + ")";
        } else {
            result_.errorMessage = "The server did not accept the greeting (state " +
                                   std::to_string(state) + ")";
        }
        return false;
    }

    JsonValue params;
    params["tcp"] = JsonValue(!config_.useUdp);
    if (config_.useUdp) {
        params["udp"] = JsonValue(true);
        params["bandwidth"] = JsonValue(static_cast<int64_t>(config_.udpBandwidth) * 1000000);
    }
    params["omit"] = JsonValue(static_cast<int64_t>(config_.omitSeconds));
    params["time"] = JsonValue(static_cast<int64_t>(config_.duration));
    params["parallel"] = JsonValue(static_cast<int64_t>(config_.numStreams));
    params["len"] = JsonValue(static_cast<int64_t>(config_.bufferLen));
    if (config_.reverse) {
        params["reverse"] = JsonValue(true);
    }
    params["client_version"] = JsonValue("3.17.1");

    if (!sendJson(controlFd, params.serialize())) return false;

    state = recvState(controlFd);
    if (state == SERVER_ERROR) {
        result_.errorMessage = "The server rejected the test parameters";
        return false;
    }
    if (state != CREATE_STREAMS) {
        result_.errorMessage = "The server answered state " + std::to_string(state) +
                               " instead of CREATE_STREAMS";
        return false;
    }

    // a UDP test is still addressed to the control port unless the server
    // says otherwise; TCP likewise
    dataPort = config_.serverPort > 0 ? config_.serverPort : CONTROL_PORT;
    return true;
}

int IperfCore::createDataConnection(int port) {
    struct addrinfo hints, *res = nullptr;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;

    std::string portStr = std::to_string(port);
    if (getaddrinfo(config_.serverAddress.c_str(), portStr.c_str(), &hints, &res) != 0 || !res) {
        return -1;
    }

    socket_t fd = ::socket(res->ai_family, res->ai_socktype, res->ai_protocol);
    if (fd < 0) {
        freeaddrinfo(res);
        return -1;
    }

    int flag = 1;
    setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, reinterpret_cast<const char*>(&flag), sizeof(flag));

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

    // Deliberately NO SO_RCVBUF / SO_SNDBUF here, which is what iperf3 does.
    //
    // A socket buffer that is set by hand turns off the kernel's receive
    // window autotuning, and the window then stays at the value we asked for.
    // That capped a download at window/RTT: 512 KB over an 8.9 ms Wi-Fi path
    // measured 459 Mbit/s, while the same link uploaded at 935 Mbit/s (the
    // upload direction is limited by the SERVER's window, which autotunes).
    // Left alone, the kernel grows the window to the bandwidth-delay product
    // and the two directions come out symmetric, as they should.
    return static_cast<int>(fd);
}

void IperfCore::runTcpTest(int controlFd, const std::string& cookie, int dataPort) {
    std::vector<socket_t> dataFds;
    for (int i = 0; i < config_.numStreams; i++) {
        int fd = createDataConnection(dataPort);
        if (fd < 0) {
            result_.errorMessage = "Failed to open data stream " + std::to_string(i);
            for (auto open : dataFds) {
#ifdef _WIN32
                closesocket(open);
#else
                close(open);
#endif
            }
            return;
        }
        if (!sendAll(fd, cookie.data(), cookie.size())) {
            result_.errorMessage = "The server refused data stream " + std::to_string(i);
#ifdef _WIN32
            closesocket(fd);
#else
            close(fd);
#endif
            for (auto open : dataFds) {
#ifdef _WIN32
                closesocket(open);
#else
                close(open);
#endif
            }
            return;
        }
        dataFds.push_back(static_cast<socket_t>(fd));
    }

    state_ = TestState::RUNNING;

    int bufSize = config_.bufferLen;
    if (bufSize < 128) bufSize = 128000;
    std::vector<char> buffer(static_cast<size_t>(bufSize), 'A');

    std::vector<int64_t> perStream(dataFds.size(), 0);
    uint64_t startTime = getTimeMs();
    uint64_t omitEnd = startTime + static_cast<uint64_t>(config_.omitSeconds) * 1000;
    uint64_t testEnd = startTime + static_cast<uint64_t>(config_.duration) * 1000;
    int lastElapsed = 0;
    int64_t lastBytes = 0;

    if (config_.reverse) {
        std::vector<char> recvBuf(256 * 1024);
        while (state_ == TestState::RUNNING && getTimeMs() < testEnd) {
            for (size_t s = 0; s < dataFds.size(); s++) {
                int n = ::recv(dataFds[s], recvBuf.data(), static_cast<int>(recvBuf.size()), 0);
                if (n <= 0) {
                    state_ = TestState::RUNNING;  // peer finished its part
                    continue;
                }
                if (getTimeMs() >= omitEnd) {
                    perStream[s] += n;
                }
            }
            uint64_t now = getTimeMs();
            int elapsed = static_cast<int>((now - startTime) / 1000);
            if (elapsed > lastElapsed) {
                lastElapsed = elapsed;
                int64_t total = 0;
                for (auto v : perStream) total += v;
                if (progressCb_ && now >= omitEnd) {
                    double instant = (total - lastBytes) * 8.0 / 1e6;
                    double average = total * 8.0 / 1e6 / std::max(1, elapsed - config_.omitSeconds);
                    progressCb_(instant, average, elapsed - config_.omitSeconds);
                }
                lastBytes = total;
            }
        }
    } else {
        while (state_ == TestState::RUNNING && getTimeMs() < testEnd) {
            for (size_t s = 0; s < dataFds.size(); s++) {
                int n = ::send(dataFds[s], buffer.data(), static_cast<int>(buffer.size()), 0);
                if (n > 0) {
                    if (getTimeMs() >= omitEnd) {
                        perStream[s] += n;
                    }
                } else if (n < 0) {
                    if (state_ != TestState::RUNNING) break;
                }
            }
            uint64_t now = getTimeMs();
            int elapsed = static_cast<int>((now - startTime) / 1000);
            if (elapsed > lastElapsed) {
                lastElapsed = elapsed;
                int64_t total = 0;
                for (auto v : perStream) total += v;
                if (progressCb_ && now >= omitEnd) {
                    double instant = (total - lastBytes) * 8.0 / 1e6;
                    double average = total * 8.0 / 1e6 / std::max(1, elapsed - config_.omitSeconds);
                    progressCb_(instant, average, elapsed - config_.omitSeconds);
                }
                lastBytes = total;
            }
        }
    }

    uint64_t endTime = getTimeMs();
    result_.totalDuration = (endTime - startTime) / 1000.0;

    int64_t totalBytes = 0;
    for (size_t s = 0; s < dataFds.size(); s++) {
        totalBytes += perStream[s];
        // The streams are NOT closed here. iperf3 closes them after TEST_END has
        // been acknowledged, and closing first leaves the server looking at a
        // stream that vanished mid-test - which then poisons the next test's
        // control exchange. workerFunc() closes them.
        openDataFds_.push_back(dataFds[s]);
    }
    result_.totalBytes = totalBytes;
}

/**
 * The 4-byte magic a UDP client sends to the server before its first
 * datagram. Captured from iperf3 3.1.3: the client sends 15 cd 5b 07, the
 * server answers 36 37 38 39 ("6789") and only then accepts datagrams. The
 * value is constant across runs, so it is a fixed handshake, not a token.
 */
static const uint32_t UDP_CONNECT_MAGIC = 0x15cd5b07;

void IperfCore::runUdpTest(int controlFd, const std::string& cookie, int dataPort) {
    (void)controlFd;
    (void)cookie;

    // A UDP test has no data TCP connection: the datagrams go straight to the
    // server's port, after a 4-byte handshake that tells it where to send the
    // statistics. Every earlier version opened a TCP stream here (as a TCP
    // test does), which the server answered with a stream that never carried
    // a byte - hence the "0 Mbps, no error" results.
    std::vector<socket_t> dataFds;
    for (int i = 0; i < config_.numStreams; i++) {
        struct addrinfo hints, *res = nullptr;
        memset(&hints, 0, sizeof(hints));
        hints.ai_family = AF_UNSPEC;
        hints.ai_socktype = SOCK_DGRAM;

        std::string portStr = std::to_string(dataPort);
        if (getaddrinfo(config_.serverAddress.c_str(), portStr.c_str(), &hints, &res) != 0 || !res) {
            result_.errorMessage = "Failed to resolve UDP stream " + std::to_string(i);
            return;
        }
        socket_t fd = ::socket(res->ai_family, res->ai_socktype, res->ai_protocol);
        if (fd < 0) {
            freeaddrinfo(res);
            result_.errorMessage = "Failed to create a UDP socket";
            return;
        }
        if (::connect(fd, res->ai_addr, static_cast<int>(res->ai_addrlen)) != 0) {
            freeaddrinfo(res);
#ifdef _WIN32
            closesocket(fd);
#else
            close(fd);
#endif
            result_.errorMessage = "Failed to connect UDP stream " + std::to_string(i);
            return;
        }
        freeaddrinfo(res);

        // the handshake: 4 bytes out, 4 bytes back
        uint32_t magic = htonl(UDP_CONNECT_MAGIC);
        if (::send(fd, reinterpret_cast<const char*>(&magic), 4, 0) != 4) {
            result_.errorMessage = "The server did not accept the UDP handshake";
#ifdef _WIN32
            closesocket(fd);
#else
            close(fd);
#endif
            return;
        }
        char ack[4] = { 0, 0, 0, 0 };
        int got = static_cast<int>(::recv(fd, ack, 4, 0));
        if (got != 4) {
            result_.errorMessage = "The server did not answer the UDP handshake";
#ifdef _WIN32
            closesocket(fd);
#else
            close(fd);
#endif
            return;
        }
        dataFds.push_back(fd);
    }

    state_ = TestState::RUNNING;

    int payload = config_.bufferLen > 0 ? config_.bufferLen : 1450;
    if (payload < 64) payload = 1450;
    // 12-byte iperf3 UDP header: seconds, microseconds, sequence number. The
    // payload fills the rest of the datagram.
    std::vector<char> packet(static_cast<size_t>(payload), 'B');

    double rateBps = static_cast<double>(config_.udpBandwidth) * 1e6 / 8.0;
    if (rateBps < payload * 8.0) rateBps = payload * 8.0;
    long intervalUs = static_cast<long>(1000000.0 * payload / rateBps);
    if (intervalUs < 1) intervalUs = 1;

    uint64_t startTime = getTimeMs();
    uint64_t omitEnd = startTime + static_cast<uint64_t>(config_.omitSeconds) * 1000;
    uint64_t testEnd = startTime + static_cast<uint64_t>(config_.duration) * 1000;
    int lastElapsed = 0;
    int64_t lastBytes = 0;
    std::vector<int64_t> perStream(dataFds.size(), 0);
    uint32_t sequence = 0;

    if (config_.reverse) {
        // The server pushes the datagrams; count what arrives. The sockets need
        // a timeout so the loop can still honour the test deadline: without it
        // the first recv() blocks until the server stops, which is after the
        // control connection has already timed out.
        struct timeval tv;
        tv.tv_sec = 0;
        tv.tv_usec = 200000;
        for (size_t s = 0; s < dataFds.size(); s++) {
            setsockopt(dataFds[s], SOL_SOCKET, SO_RCVTIMEO,
                       reinterpret_cast<const char*>(&tv), sizeof(tv));
        }
        std::vector<char> recvBuf(65536);
        while (state_ == TestState::RUNNING && getTimeMs() < testEnd) {
            for (size_t s = 0; s < dataFds.size(); s++) {
                int n = ::recv(dataFds[s], recvBuf.data(), static_cast<int>(recvBuf.size()), 0);
                if (n <= 0) continue;
                if (getTimeMs() >= omitEnd) {
                    perStream[s] += n;
                }
            }
            uint64_t now = getTimeMs();
            int elapsed = static_cast<int>((now - startTime) / 1000);
            if (elapsed > lastElapsed) {
                lastElapsed = elapsed;
                int64_t total = 0;
                for (auto v : perStream) total += v;
                if (progressCb_ && now >= omitEnd) {
                    double instant = (total - lastBytes) * 8.0 / 1e6;
                    double average = total * 8.0 / 1e6 / std::max(1, elapsed - config_.omitSeconds);
                    progressCb_(instant, average, elapsed - config_.omitSeconds);
                }
                lastBytes = total;
            }
        }
    } else {
        // Pace the datagrams against a planned schedule, not by sleeping once
        // per packet: sleep_for on this platform overshoots a sub-millisecond
        // interval by an order of magnitude (measured: a 117 us request woke
        // after ~11 ms), which held a 100 Mbit/s test down to 1 Mbit/s. Keeping
        // the schedule and emitting as many datagrams as are due catches up on
        // every wake-up, so the rate is right however coarse the timer is.
        uint64_t startUs = nowMicros();
        uint64_t nextUs = startUs;
        // everything below is in microseconds: mixing in nanoseconds here made
        // the schedule run away from the clock and the test sent 26 datagrams
        // in 3 seconds instead of 25000.
        const uint64_t intervalUsU = static_cast<uint64_t>(intervalUs > 0 ? intervalUs : 1);
        while (state_ == TestState::RUNNING && getTimeMs() < testEnd) {
            uint64_t cur = nowMicros();
            int burst = 0;
            while (nextUs <= cur && burst < 512) {
                uint64_t stampUs = nextUs;
                uint32_t sec = htonl(static_cast<uint32_t>(stampUs / 1000000ULL));
                uint32_t usec = htonl(static_cast<uint32_t>(stampUs % 1000000ULL));
                for (size_t s = 0; s < dataFds.size(); s++) {
                    if (payload >= 12) {
                        uint32_t seq = htonl(sequence);
                        memcpy(packet.data(), &sec, 4);
                        memcpy(packet.data() + 4, &usec, 4);
                        memcpy(packet.data() + 8, &seq, 4);
                    }
                    int n = ::send(dataFds[s], packet.data(), payload, 0);
                    if (n > 0 && stampUs / 1000ULL >= omitEnd) {
                        perStream[s] += n;
                    }
                    sequence++;
                }
                nextUs += intervalUsU;
                burst++;
            }

            uint64_t now = getTimeMs();
            int elapsed = static_cast<int>((now - startTime) / 1000);
            if (elapsed > lastElapsed) {
                lastElapsed = elapsed;
                int64_t total = 0;
                for (auto v : perStream) total += v;
                if (progressCb_ && now >= omitEnd) {
                    double instant = (total - lastBytes) * 8.0 / 1e6;
                    double average = total * 8.0 / 1e6 / std::max(1, elapsed - config_.omitSeconds);
                    progressCb_(instant, average, elapsed - config_.omitSeconds);
                }
                lastBytes = total;
            }

            // sleep only until the next datagram is due, and never longer than
            // a millisecond, so the catch-up loop stays responsive
            uint64_t waitUs = nextUs > nowMicros() ? (nextUs - nowMicros()) : 0;
            if (waitUs > 1000) waitUs = 1000;
            if (waitUs > 0) {
                std::this_thread::sleep_for(std::chrono::microseconds(waitUs));
            }
        }
    }

    uint64_t endTime = getTimeMs();
    result_.totalDuration = (endTime - startTime) / 1000.0;

    int64_t totalBytes = 0;
    for (size_t s = 0; s < dataFds.size(); s++) {
        totalBytes += perStream[s];
        openDataFds_.push_back(dataFds[s]);
    }
    result_.totalBytes = totalBytes;
}

void IperfCore::workerFunc() {
    result_ = TestResult();

    socket_t controlFd = -1;
    std::string cookie;
    int dataPort = CONTROL_PORT;

    if (!connectControl(controlFd)) {
        result_.errorMessage = "Failed to connect to server";
        state_ = TestState::ERROR;
        if (resultCb_) resultCb_(result_);
        return;
    }

    if (!negotiate(controlFd, cookie, dataPort)) {
        if (result_.errorMessage.empty()) {
            result_.errorMessage = "Parameter negotiation failed";
        }
#ifdef _WIN32
        closesocket(controlFd);
#else
        close(controlFd);
#endif
        state_ = TestState::ERROR;
        if (resultCb_) resultCb_(result_);
        return;
    }

    if (config_.useUdp) {
        runUdpTest(controlFd, cookie, dataPort);
    } else {
        runTcpTest(controlFd, cookie, dataPort);
    }

    // ---- results exchange -------------------------------------------------
    // The client signals TEST_END, then the server walks the remaining states
    // on its own: TEST_START, TEST_RUNNING, EXCHANGE_RESULTS. Reading only the
    // first byte here desynchronised everything that followed.
    sendAll(controlFd, "\x04", 1);

    bool sawExchange = false;
    for (int guard = 0; guard < 8; guard++) {
        int state = recvState(controlFd);
        if (state < 0) break;
        if (state == EXCHANGE_RESULTS) {
            sawExchange = true;
            break;
        }
        if (state == SERVER_ERROR) {
            result_.errorMessage = "The server reported an error after the test";
            break;
        }
    }

    int64_t clientBytes = result_.totalBytes;
    double duration = result_.totalDuration > 0.1 ? result_.totalDuration : 1.0;

    if (sawExchange) {
        JsonValue clientResults;
        clientResults["cpu_util_total"] = JsonValue(0.0);
        clientResults["cpu_util_user"] = JsonValue(0.0);
        clientResults["cpu_util_system"] = JsonValue(0.0);
        clientResults["sender_has_retransmits"] = JsonValue(static_cast<int64_t>(config_.reverse ? -1 : 0));

        JsonValue streams;
        for (int i = 0; i < config_.numStreams; i++) {
            JsonValue stream;
            stream["id"] = JsonValue(static_cast<int64_t>(i + 1));
            stream["bytes"] = JsonValue(clientBytes / std::max(1, config_.numStreams));
            stream["retransmits"] = JsonValue(static_cast<int64_t>(-1));
            stream["jitter"] = JsonValue(0.0);
            stream["errors"] = JsonValue(static_cast<int64_t>(0));
            stream["packets"] = JsonValue(static_cast<int64_t>(0));
            streams.push_back(stream);
        }
        clientResults["streams"] = streams;
        sendJson(controlFd, clientResults.serialize());

        std::string serverJson = recvJson(controlFd);
        if (!serverJson.empty()) {
            // The server's numbers are what actually arrived, so they win.
            // Field names are iperf3's own, captured from this server's reply:
            //   {"streams":[{"id":1,"bytes":N,"retransmits":-1,
            //                "jitter":<seconds>,"errors":<lost>,"packets":N,
            //                "start_time":0,"end_time":<seconds>}]}
            // `jitter` is in SECONDS (multiply by 1000 for ms) and lost
            // datagrams are reported as `errors`, not `lost_packets`; the
            // earlier names never matched, so UDP always reported 0 ms / 0 %.
            JsonValue root = JsonValue::parse(serverJson);
            if (root.has("streams")) {
                std::vector<JsonValue>& streamsIn = root["streams"].getArray();
                int64_t serverBytes = 0;
                double jitterMsSum = 0.0;
                double lost = 0.0;
                double packets = 0.0;
                double span = 0.0;
                for (size_t i = 0; i < streamsIn.size(); i++) {
                    JsonValue& s = streamsIn[i];
                    if (s.has("bytes")) serverBytes += s["bytes"].asInt();
                    if (s.has("jitter")) jitterMsSum += s["jitter"].asDouble() * 1000.0;
                    if (s.has("errors")) lost += s["errors"].asDouble();
                    if (s.has("packets")) packets += s["packets"].asDouble();
                    if (s.has("end_time") && s.has("start_time")) {
                        span = std::max(span, s["end_time"].asDouble() - s["start_time"].asDouble());
                    }
                }
                if (serverBytes > 0) {
                    clientBytes = serverBytes;
                }
                if (span > 0.05) {
                    duration = span;
                }
                result_.totalJitterMs = jitterMsSum;
                result_.streamResults.clear();
                for (size_t i = 0; i < streamsIn.size(); i++) {
                    StreamResult sr;
                    JsonValue& s = streamsIn[i];
                    if (s.has("bytes")) sr.bytesTransferred = s["bytes"].asInt();
                    if (s.has("jitter")) sr.jitterMs = s["jitter"].asDouble() * 1000.0;
                    if (s.has("errors")) sr.packetsLost = static_cast<uint64_t>(s["errors"].asInt());
                    if (s.has("packets")) {
                        int64_t total = s["packets"].asInt();
                        sr.packetsTransferred = total > static_cast<int64_t>(sr.packetsLost)
                            ? static_cast<uint64_t>(total - static_cast<int64_t>(sr.packetsLost))
                            : 0;
                        sr.packetLossPercent = total > 0
                            ? sr.packetsLost * 100.0 / static_cast<double>(total) : 0.0;
                    }
                    sr.bandwidthMbps = sr.bytesTransferred * 8.0 / 1e6 / duration;
                    result_.streamResults.push_back(sr);
                }
                if (config_.useUdp && packets > 0) {
                    result_.totalLossPercent = lost * 100.0 / packets;
                }
            }
        }

        recvState(controlFd);          // DISPLAY_RESULTS
        sendAll(controlFd, "\x10", 1); // IPERF_DONE
    }

    // Only now, after the server has walked the whole exchange, are the data
    // streams closed - the same order iperf3 uses. Closing them at the end of
    // the test left the server with a stream that disappeared mid-test.
    for (size_t i = 0; i < openDataFds_.size(); i++) {
#ifdef _WIN32
        closesocket(openDataFds_[i]);
#else
        close(openDataFds_[i]);
#endif
    }
    openDataFds_.clear();

    result_.totalBytes = clientBytes;
    result_.totalBandwidthMbps = clientBytes * 8.0 / 1e6 / duration;

#ifdef _WIN32
    closesocket(controlFd);
#else
    close(controlFd);
#endif

    result_.success = result_.errorMessage.empty();
    if (result_.success) {
        if (result_.streamResults.empty()) {
            StreamResult sr;
            sr.bytesTransferred = clientBytes;
            sr.bandwidthMbps = result_.totalBandwidthMbps;
            result_.streamResults.push_back(sr);
        }
        state_ = TestState::COMPLETED;
    } else {
        state_ = TestState::ERROR;
    }
    if (resultCb_) resultCb_(result_);
}

} // namespace iperf
