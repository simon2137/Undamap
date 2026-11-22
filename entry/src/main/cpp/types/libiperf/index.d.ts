/**
 * The native iperf3 client of libiperf_napi.so.
 *
 * HarmonyOS has no iperf3 binary, so the app speaks the iperf3 control
 * protocol itself and exposes the same numbers the command line tool's
 * JSON output would (see src/lib/iperfRunner.ts of the web app).
 */
export interface IperfNativeConfig {
  serverAddress: string;
  serverPort: number;
  duration: number;
  numStreams: number;
  bufferLen: number;
  omitSeconds: number;
  reverse: boolean;
  useUdp: boolean;
  udpBandwidth: number;
}

export interface IperfNativeProgress {
  instantMbps: number;
  totalMbps: number;
  elapsed: number;
  updated: boolean;
}

export interface IperfNativeStream {
  bytesTransferred: number;
  bandwidthMbps: number;
  jitterMs: number;
  packetLossPercent: number;
}

export interface IperfNativeResult {
  success: boolean;
  errorMessage: string;
  totalBandwidthMbps: number;
  totalJitterMs: number;
  totalLossPercent: number;
  totalBytes: number;
  totalDuration: number;
  hasResult: boolean;
  lostPackets: number;
  packetsReceived: number;
  streamResults: IperfNativeStream[];
}

export const createInstance: () => string;
export const destroyInstance: (instanceId: string) => void;
export const startTest: (instanceId: string, config: IperfNativeConfig) => void;
export const stopTest: (instanceId: string) => void;
export const getState: (instanceId: string) => number;
export const getProgress: (instanceId: string) => IperfNativeProgress;
export const getResult: (instanceId: string) => IperfNativeResult;
