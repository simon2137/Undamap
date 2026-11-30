/**
 * Iperf.ets - the speed test. The web app runs the iperf3 command line and
 * reads its JSON; HarmonyOS has no iperf3 binary, so the same arguments are
 * translated into the native client's configuration and its numbers are
 * mapped back into the app's IperfTestProperty.
 */
import iperfNative, { IperfNativeConfig, IperfNativeResult } from 'libiperf_napi.so';
import { socket } from '@kit.NetworkKit';
import { IperfTestProperty } from '../model/Types';
import { parseServerAddress } from '../model/ServerAddress';
import { DEFAULT_IPERF_PORT } from '../model/Defaults';
import { getLogger } from '../common/Log';
import { t } from '../common/I18n';

const logger = getLogger('iperf');

/** A human version string, like `iperf3 --version`'s first line. */
export const IPERF_VERSION: string = 'iperf3 3.17 (Wi-Fi Heatmapper native client)';

export class IperfError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'IperfError';
  }
}

let probing: boolean = false;
let available: boolean = false;
/** The mock mode's sequence, so consecutive tests differ like real ones. */
let mockStep: number = 0;

/** set by stopIperfTest, so a running mock test gives up like a real one */
let mockStopped: boolean = false;

/**
 * Wait, in small steps, so the mock takes as long as the real test would and
 * can be cancelled. Returns false when the test was stopped.
 */
async function mockWait(seconds: number): Promise<boolean> {
  const total: number = Math.max(1, Math.min(seconds, 10)) * 1000;
  let waited: number = 0;
  while (waited < total) {
    if (mockStopped) {
      return false;
    }
    const step: number = Math.min(100, total - waited);
    await sleep(step);
    waited += step;
  }
  return !mockStopped;
}

/** The developer mock mode (WIFI_HEATMAPPER_MOCK=1 in the web app). */
function mockMode(): boolean {
  return AppStorage.get<boolean>('mockMode') ?? false;
}

/** Is the native client usable on this device? */
export function iperf3Version(): string | null {
  if (probing) {
    return available ? IPERF_VERSION : null;
  }
  probing = true;
  try {
    const id: string = iperfNative.createInstance();
    iperfNative.destroyInstance(id);
    available = true;
    return IPERF_VERSION;
  } catch (e) {
    logger.warn(`The native iperf3 client is not available: ${e instanceof Error ? e.message : String(e)}`);
    available = false;
    return null;
  }
}

/** A number with an optional K/M/G suffix, as iperf3's -b takes it. */
export function parseBandwidth(text: string): number {
  const match = /^([\d.]+)\s*([KMGkmg])?$/.exec(text.trim());
  if (match === null) {
    return 0;
  }
  const value: number = Number(match[1]);
  const unit: string = match[2] !== undefined ? match[2].toUpperCase() : '';
  if (unit === 'K') {
    return value / 1000;
  }
  if (unit === 'M') {
    return value;
  }
  if (unit === 'G') {
    return value * 1000;
  }
  return value / 1e6;
}

export interface IperfConfig {
  host: string;
  port: number;
  duration: number;
  reverse: boolean;
  udp: boolean;
  extra: string[];
}

/** Translate the extra options into the native client's configuration. */
export function nativeConfig(config: IperfConfig): IperfNativeConfig {
  const out: IperfNativeConfig = {
    serverAddress: config.host,
    serverPort: config.port,
    duration: Math.max(1, Math.round(config.duration)),
    numStreams: 1,
    // 0 means "not given": the native client then picks iperf3's own default
    // for the protocol (128 KB writes for TCP, a 1460-byte datagram for UDP).
    // A single value here cannot serve both - 128 KB is larger than any UDP
    // datagram, and a 1450-byte TCP write wastes most of the window.
    bufferLen: 0,
    omitSeconds: 0,
    reverse: config.reverse,
    useUdp: config.udp,
    // iperf3's own default when -b is absent is 1 Mbit/s, which makes a UDP
    // test look broken. The app's default commands always pass -b 100M, so
    // this only matters if a user clears them; 0 tells the native side to use
    // its own default (100 Mbit/s) instead of silently testing at 1 Mbit/s.
    udpBandwidth: 0,
  };
  const extra: string[] = config.extra;
  let i: number = 0;
  while (i < extra.length) {
    const arg: string = extra[i];
    const next: string = i + 1 < extra.length ? extra[i + 1] : '';
    if (arg === '-b' || arg === '--bandwidth') {
      out.udpBandwidth = parseBandwidth(next);
      i += 2;
      continue;
    }
    if (arg.startsWith('--bandwidth=')) {
      out.udpBandwidth = parseBandwidth(arg.substring('--bandwidth='.length));
      i++;
      continue;
    }
    if (arg === '-P' || arg === '--parallel') {
      const n: number = Number(next);
      if (Number.isFinite(n) && n >= 1) {
        out.numStreams = Math.floor(n);
      }
      i += 2;
      continue;
    }
    if (arg === '-l' || arg === '--length') {
      const n: number = Number(next);
      if (Number.isFinite(n) && n > 0) {
        out.bufferLen = Math.floor(n);
      }
      i += 2;
      continue;
    }
    if (arg === '-O' || arg === '--omit') {
      const n: number = Number(next);
      if (Number.isFinite(n) && n >= 0) {
        out.omitSeconds = Math.floor(n);
      }
      i += 2;
      continue;
    }
    i++;
  }
  return out;
}

let runningInstance: string = '';

/** Run one test and return its numbers, or throw with iperf3's reason. */
export async function runIperfTest(
  host: string,
  port: number,
  duration: number,
  reverse: boolean,
  udp: boolean,
  extra: string[],
): Promise<IperfTestProperty> {
  if (mockMode()) {
    // the web app's mock answers like iperf3 would, so the UI works offline;
    // it takes the configured duration, so the progress panel behaves as usual
    mockStopped = false;
    if (!(await mockWait(duration))) {
      throw new IperfError(t('The speed test was stopped.'));
    }
    mockStep += 1;
    const wobble: number = ((mockStep * 7919) % 17) / 100;
    if (udp) {
      const jitter: number = 0.4 + ((mockStep * 37) % 23) / 10;
      const lost: number = (mockStep * 13) % 7;
      return {
        bitsPerSecond: Math.round((95 + wobble * 20) * 1e6),
        retransmits: 0,
        jitterMs: Math.round(jitter * 10000) / 10000,
        lostPackets: lost,
        packetsReceived: Math.round(duration * 8000 - lost),
        signalStrength: 0,
      };
    }
    const base: number = reverse ? 820 : 610;
    const value: number = base * (0.55 + wobble) * (reverse ? 1 : 1);
    return {
      bitsPerSecond: Math.round(value * 1e6),
      retransmits: 0,
      jitterMs: null,
      lostPackets: null,
      packetsReceived: null,
      signalStrength: 0,
    };
  }
  if (iperf3Version() === null) {
    throw new IperfError(t('the native iperf3 client is not available'));
  }
  const config: IperfNativeConfig = nativeConfig({
    host: host,
    port: port,
    duration: duration,
    reverse: reverse,
    udp: udp,
    extra: extra,
  });
  const instance: string = iperfNative.createInstance();
  runningInstance = instance;
  try {
    iperfNative.startTest(instance, config);
    const deadline: number = Date.now() + (config.duration + 20) * 1000;
    let result: IperfNativeResult | null = null;
    while (Date.now() < deadline) {
      await sleep(150);
      const state: number = iperfNative.getState(instance);
      const current: IperfNativeResult = iperfNative.getResult(instance);
      if (current.hasResult) {
        result = current;
        break;
      }
      if (state === 4) {
        throw new IperfError(current.errorMessage !== '' ? current.errorMessage : t('the speed test failed'));
      }
    }
    if (result === null) {
      iperfNative.stopTest(instance);
      throw new IperfError(t('the speed test did not finish in time'));
    }
    if (!result.success) {
      throw new IperfError(result.errorMessage !== '' ? result.errorMessage : t('the speed test failed'));
    }
    return toProperty(result, udp);
  } finally {
    runningInstance = '';
    try {
      iperfNative.destroyInstance(instance);
    } catch (e) {
      logger.warn(`Destroying the iperf3 instance failed: ${e instanceof Error ? e.message : String(e)}`);
    }
  }
}

/** Stop the running test at once (a cancelled measurement). */
export function stopIperfTest(): void {
  mockStopped = true;
  if (runningInstance === '') {
    return;
  }
  try {
    iperfNative.stopTest(runningInstance);
  } catch (e) {
    logger.warn(`Stopping the iperf3 test failed: ${e instanceof Error ? e.message : String(e)}`);
  }
}

function toProperty(result: IperfNativeResult, udp: boolean): IperfTestProperty {
  const bitsPerSecond: number = Math.round(result.totalBandwidthMbps * 1e6);
  if (!Number.isFinite(bitsPerSecond)) {
    throw new IperfError(t('No bits per second found in iperf results. This is fatal.'));
  }
  const property: IperfTestProperty = {
    bitsPerSecond: bitsPerSecond,
    retransmits: 0,
    jitterMs: udp ? result.totalJitterMs : null,
    lostPackets: udp ? Math.round(result.lostPackets) : null,
    packetsReceived: udp ? Math.round(result.packetsReceived) : null,
    signalStrength: 0,
  };
  return property;
}

/** A TCP connection check for "Test connection" and planSpeedTest(). */
export async function canConnect(host: string, port: number, timeoutMs: number): Promise<boolean> {
  if (mockMode()) {
    return true;
  }
  const tcp = socket.constructTCPSocketInstance();
  const family: number = host.indexOf(':') !== -1 ? 2 : 1;
  const address: socket.NetAddress = { address: host, port: port, family: family };
  try {
    await tcp.connect({ address: address, timeout: timeoutMs });
    await tcp.close();
    return true;
  } catch (e) {
    logger.debug(`TCP connect to ${host}:${port} failed: ${e instanceof Error ? e.message : String(e)}`);
    try {
      await tcp.close();
    } catch (ignored) {
      // the socket never opened
    }
    return false;
  }
}

function sleep(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void) => {
    setTimeout(resolve, ms);
  });
}