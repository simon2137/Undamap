/**
 * WifiScanner.ets - reading the current Wi-Fi connection, the HarmonyOS
 * implementation of the app's WifiActions (src/lib/wifiScanner-*.ts).
 *
 * HarmonyOS reports the connection through @ohos.wifiManager: the linked
 * info gives SSID, BSSID, RSSI, frequency, link speed and standard; the scan
 * list gives the security type (and other networks, for the record). The
 * noise floor is not reported, so `noise` is null - exactly what the Windows
 * backend of the web app does.
 */
import { wifiManager } from '@kit.ConnectivityKit';
import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { WifiResults, WifiScanResults } from '../model/Types';
import { emptyWifiResults } from '../model/Defaults';
import { normalizeMacAddress, percentageToRssi, rssiToPercentage } from '../model/Format';
import { getLogger } from '../common/Log';
import { fill, t } from '../common/I18n';

const logger = getLogger('wifi');

/**
 * The longest a fresh scan may take to land in getScanInfoList().
 *
 * Measured on a real tablet (DAL-W20, OpenHarmony 7.0.0.111) with 9 accepted
 * scans: 627, 628, 785, 948, 1600, 1606, 1761, 1766, 1915 ms. Median 1600 ms,
 * so 2x median = 3200 ms (the rule: set the constant to twice the median).
 * The old 3000 ms was below the worst observed case and is replaced.
 */
const SCAN_SETTLE_MS: number = 3200;
/** How often the scan list is re-read while waiting for a fresh scan. */
const SCAN_POLL_MS: number = 150;

function delay(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void): void => {
    setTimeout(resolve, ms);
  });
}

/**
 * What identifies the radios a scan currently lists, so a fresh scan can be
 * told apart from the stale list. RSSI is part of it because a rescan of an
 * unchanged neighbourhood still moves the numbers.
 */
function scanSignature(list: wifiManager.WifiScanInfo[]): string {
  const parts: string[] = [];
  for (const item of list) {
    parts.push(`${item.bssid}:${item.rssi}`);
  }
  parts.sort();
  return parts.join('|');
}

/**
 * The message the web app shows when there is no connection.
 *
 * A function, not a constant: t() reads the language at call time, and a
 * module-level constant would freeze whichever language was in force when
 * the module loaded. These sentences end up in the measurement panel's body
 * (job.error), which is the only place they are shown, so they are
 * translated here rather than there.
 */
export function notConnectedMessage(): string {
  return t('Wi-Fi is off or not connected to a network.');
}
/** A scan the system refused because the last one was too recent. */
function scanRejectedMessage(): string {
  return t('The system refused to scan again so soon after the last scan. Measure this spot again in a few seconds.');
}
function locationMessage(): string {
  return t('Wi-Fi Heatmapper needs the Location permission to read Wi-Fi networks. Allow it in Settings, then try again.');
}

export class WifiScanner {
  /** true while a developer mock mode is on (no Wi-Fi hardware needed). */
  static isMock(): boolean {
    return AppStorage.get<boolean>('mockMode') ?? false;
  }

  /** Ask for the permissions Wi-Fi readings need (location is user granted). */
  static async ensurePermissions(context: common.UIAbilityContext): Promise<boolean> {
    const permissions: Permissions[] = [
      'ohos.permission.APPROXIMATELY_LOCATION',
      'ohos.permission.LOCATION',
    ];
    try {
      const atManager = abilityAccessCtrl.createAtManager();
      const result = await atManager.requestPermissionsFromUser(context, permissions);
      for (const code of result.authResults) {
        if (code !== 0 && code !== -1) {
          logger.warn(`Location permission not granted: ${code}`);
          return false;
        }
      }
      return true;
    } catch (e) {
      logger.warn(`Requesting permissions failed: ${e instanceof Error ? e.message : String(e)}`);
      return false;
    }
  }

  private static async isWifiOn(): Promise<boolean> {
    try {
      return wifiManager.isWifiActive();
    } catch (e) {
      return false;
    }
  }

  /** Can the Wi-Fi be read? "" or a reason to show (preflightSettings). */
  static async preflightSettings(): Promise<WifiScanResults> {
    if (WifiScanner.isMock()) {
      return { SSIDs: [], reason: '' };
    }
    if (!(await WifiScanner.isWifiOn())) {
      return { SSIDs: [], reason: notConnectedMessage() };
    }
    return { SSIDs: [], reason: '' };
  }

  /** The current connection, as one WifiResults. */
  static async getWifi(): Promise<WifiScanResults> {
    if (WifiScanner.isMock()) {
      return { SSIDs: [MockWifi.reading()], reason: '' };
    }
    try {
      if (!(await WifiScanner.isWifiOn())) {
        return { SSIDs: [], reason: notConnectedMessage() };
      }
      const info = await wifiManager.getLinkedInfo();
      if (info.ssid === '' || info.connState !== wifiManager.ConnState.CONNECTED) {
        return { SSIDs: [], reason: notConnectedMessage() };
      }
      const reading: WifiResults = emptyWifiResults();
      reading.ssid = info.ssid;
      // HarmonyOS hands back "7c:35:4a:fb:eb:b4"; every backend of the web
      // app normalises at the point it reads the system (wifiScanner-*.ts),
      // and a survey file stores the bare 12 hex digits.
      reading.bssid = normalizeMacAddress(info.bssid);
      reading.rssi = info.rssi;
      reading.signalStrength = rssiToPercentage(info.rssi);
      reading.channel = channelFromFrequency(info.frequency);
      reading.band = bandFromFrequency(info.frequency);
      reading.channelWidth = channelWidthMhz(info.channelWidth);
      reading.txRate = info.linkSpeed;
      reading.phyMode = phyModeOf(info.wifiStandard);
      reading.security = await securityForBssid(info.bssid);
      reading.currentSSID = true;
      reading.noise = null;
      return { SSIDs: [reading], reason: '' };
    } catch (e) {
      const message: string = e instanceof Error ? e.message : String(e);
      logger.warn(`getWifi failed: ${message}`);
      return { SSIDs: [], reason: fill(t('Cannot get wifi info: {message}'), { 'message': message }) };
    }
  }

  /**
   * Nearby networks, strongest first, the current one marked.
   *
   * With `fresh` the system is asked to scan now instead of returning what
   * it last saw: a measurement does that once, before the speed test, when
   * the survey scans (lib/nearby-networks.ts upstream). A stale list would
   * claim the access points of the last spot.
   */
  static async scanWifi(fresh: boolean = false): Promise<WifiScanResults> {
    if (WifiScanner.isMock()) {
      return { SSIDs: MockWifi.neighbourhood(), reason: '' };
    }
    try {
      if (!(await WifiScanner.isWifiOn())) {
        return { SSIDs: [], reason: notConnectedMessage() };
      }
      if (fresh) {
        // Remember the stale list first: `scan()` returns as soon as the
        // request is queued, and the results land later. Polling for a change
        // beats sleeping a fixed 3s - it returns as soon as the radios move,
        // and the timeout only bounds the worst case.
        let before: string = '';
        try {
          before = scanSignature(await wifiManager.getScanInfoList());
        } catch (e) {
          logger.warn(`getScanInfoList before scan failed: ${e instanceof Error ? e.message : String(e)}`);
        }
        const queued: boolean = await WifiScanner.rescan();
        if (!queued) {
          // The system refuses a scan that comes too soon after the last one.
          // The list is then the previous scan's, and saving it would attach
          // another spot's access points to this point. Report it instead: the
          // point is still saved, without the scan (same as a failed scan in
          // the web app).
          logger.info('scan settle 0 ms (REJECTED)');
          return { SSIDs: [], reason: scanRejectedMessage() };
        }
        {
          // Time the wait, not just the outcome: SCAN_SETTLE_MS is only a
          // ceiling, and the ceiling can only be justified or lowered against a
          // measurement. One line per scan, at info level, so it survives a
          // release build's log level.
          const scanStart: number = Date.now();
          const deadline: number = scanStart + SCAN_SETTLE_MS;
          let settled: boolean = false;
          while (Date.now() < deadline) {
            await delay(SCAN_POLL_MS);
            try {
              if (scanSignature(await wifiManager.getScanInfoList()) !== before) {
                settled = true;
                break;
              }
            } catch (e) {
              logger.warn(`getScanInfoList poll failed: ${e instanceof Error ? e.message : String(e)}`);
              break;
            }
          }
          logger.info(`scan settle ${Date.now() - scanStart} ms (${settled ? 'changed' : 'TIMEOUT'})`);
        }
      }
      const current = await WifiScanner.getWifi();
      const currentBssid: string = current.SSIDs.length > 0 ? current.SSIDs[0].bssid : '';
      const list = await wifiManager.getScanInfoList();
      const results: WifiResults[] = [];
      for (const item of list) {
        const reading: WifiResults = emptyWifiResults();
        reading.ssid = item.ssid;
        reading.bssid = normalizeMacAddress(item.bssid);
        reading.rssi = item.rssi;
        reading.signalStrength = rssiToPercentage(item.rssi);
        reading.channel = channelFromFrequency(item.frequency);
        reading.band = bandFromFrequency(item.frequency);
        reading.channelWidth = item.channelWidth;
        reading.txRate = 0;
        reading.phyMode = phyModeOfCategory(item.supportedWifiCategory);
        reading.security = securityName(item.securityType);
        reading.currentSSID = reading.bssid === currentBssid;
        reading.noise = null;
        results.push(reading);
      }
      results.sort((a: WifiResults, b: WifiResults): number => b.signalStrength - a.signalStrength);
      return { SSIDs: results, reason: '' };
    } catch (e) {
      const message: string = e instanceof Error ? e.message : String(e);
      logger.warn(`scanWifi failed: ${message}`);
      return { SSIDs: [], reason: fill(t('Cannot get wifi info: {message}'), { 'message': message }) };
    }
  }

  /**
   * Ask the system to scan, then read the list (for the record).
   *
   * `scan()` is deprecated since API 10 and needs SET_WIFI_INFO plus both
   * location permissions; `startScan()` (API 21+) needs only SET_WIFI_INFO.
   * Returns whether the request was accepted: a rejected request must not be
   * waited on, or the settle loop just burns SCAN_SETTLE_MS and reports
   * TIMEOUT for a scan that never happened.
   */
  static async rescan(): Promise<boolean> {
    try {
      wifiManager.startScan();
      return true;
    } catch (e) {
      const message: string = e instanceof Error ? e.message : String(e);
      logger.warn(`startScan() failed: ${message}`);
      return false;
    }
  }
}

/** 5180 MHz -> 36, 2437 MHz -> 6, 5955 MHz -> 1. */
export function channelFromFrequency(frequency: number): number {
  if (frequency <= 0) {
    return 0;
  }
  if (frequency < 3000) {
    return Math.round((frequency - 2407) / 5);
  }
  if (frequency < 5925) {
    return Math.round((frequency - 5000) / 5);
  }
  return Math.round((frequency - 5950) / 5);
}

/** The band in GHz, as the web app stores it (2.4, 5 or 6). */
export function bandFromFrequency(frequency: number): number {
  if (frequency <= 0) {
    return 0;
  }
  if (frequency < 3000) {
    return 2.4;
  }
  if (frequency < 5925) {
    return 5;
  }
  return 6;
}

export function channelWidthMhz(width: wifiManager.WifiChannelWidth): number {
  switch (width) {
    case wifiManager.WifiChannelWidth.WIDTH_20MHZ:
      return 20;
    case wifiManager.WifiChannelWidth.WIDTH_40MHZ:
      return 40;
    case wifiManager.WifiChannelWidth.WIDTH_80MHZ:
      return 80;
    case wifiManager.WifiChannelWidth.WIDTH_160MHZ:
      return 160;
    case wifiManager.WifiChannelWidth.WIDTH_80MHZ_PLUS:
      return 80;
    default:
      return 0;
  }
}

export function phyModeOf(standard: wifiManager.WifiStandard): string {
  switch (standard) {
    case wifiManager.WifiStandard.WIFI_STANDARD_11A:
      return '11a';
    case wifiManager.WifiStandard.WIFI_STANDARD_11B:
      return '11b';
    case wifiManager.WifiStandard.WIFI_STANDARD_11G:
      return '11g';
    case wifiManager.WifiStandard.WIFI_STANDARD_11N:
      return '11n';
    case wifiManager.WifiStandard.WIFI_STANDARD_11AC:
      return '11ac';
    case wifiManager.WifiStandard.WIFI_STANDARD_11AX:
      return '11ax';
    case wifiManager.WifiStandard.WIFI_STANDARD_11AD:
      return '11ad';
    default:
      return '';
  }
}

export function phyModeOfCategory(category: wifiManager.WifiCategory): string {
  switch (category) {
    case wifiManager.WifiCategory.WIFI6:
    case wifiManager.WifiCategory.WIFI6_PLUS:
      return '11ax';
    case wifiManager.WifiCategory.WIFI7:
    case wifiManager.WifiCategory.WIFI7_PLUS:
      return '11be';
    default:
      return '';
  }
}

/** The security type as the web app names it ("WPA2 Personal", "Open", …). */
export function securityName(type: wifiManager.WifiSecurityType): string {
  switch (type) {
    case wifiManager.WifiSecurityType.WIFI_SEC_TYPE_OPEN:
      return 'None';
    case wifiManager.WifiSecurityType.WIFI_SEC_TYPE_WEP:
      return 'WEP';
    case wifiManager.WifiSecurityType.WIFI_SEC_TYPE_PSK:
      return 'WPA/WPA2 Personal';
    case wifiManager.WifiSecurityType.WIFI_SEC_TYPE_SAE:
      return 'WPA3 Personal';
    case wifiManager.WifiSecurityType.WIFI_SEC_TYPE_EAP:
      return 'WPA/WPA2 Enterprise';
    case wifiManager.WifiSecurityType.WIFI_SEC_TYPE_EAP_SUITE_B:
      return 'WPA3 Enterprise';
    case wifiManager.WifiSecurityType.WIFI_SEC_TYPE_OWE:
      return 'OWE';
    case wifiManager.WifiSecurityType.WIFI_SEC_TYPE_WAPI_CERT:
      return 'WAPI Certificate';
    case wifiManager.WifiSecurityType.WIFI_SEC_TYPE_WAPI_PSK:
      return 'WAPI PSK';
    default:
      return '';
  }
}

/** The security of the access point with this BSSID, or "". */
async function securityForBssid(bssid: string): Promise<string> {
  const target: string = normalizeMacAddress(bssid);
  try {
    const list = await wifiManager.getScanInfoList();
    for (const item of list) {
      if (normalizeMacAddress(item.bssid) === target) {
        return securityName(item.securityType);
      }
    }
  } catch (e) {
    logger.debug(`Reading the security type failed: ${e instanceof Error ? e.message : String(e)}`);
  }
  return '';
}

/**
 * Mock readings for machines without Wi-Fi (WIFI_HEATMAPPER_MOCK in the web
 * app): a random walk around a plausible signal, with a fixed network name.
 */
export class MockWifi {
  private static signal: number = 72;
  private static step: number = 0;

  static reading(): WifiResults {
    const delta: number = ((MockWifi.step * 7919) % 11) - 5;
    MockWifi.step += 1;
    MockWifi.signal = Math.min(95, Math.max(28, MockWifi.signal + delta));
    const rssi: number = percentageToRssi(MockWifi.signal);
    const reading: WifiResults = emptyWifiResults();
    reading.ssid = 'Mock Network';
    reading.bssid = '9e05d696e830';
    reading.rssi = rssi;
    reading.noise = -92;
    reading.signalStrength = rssiToPercentage(rssi);
    reading.channel = 44;
    reading.band = 5;
    reading.channelWidth = 80;
    reading.txRate = 866;
    reading.phyMode = '11ax';
    reading.security = 'WPA3 Personal';
    reading.currentSSID = true;
    return reading;
  }

  static neighbourhood(): WifiResults[] {
    const list: WifiResults[] = [];
    const current: WifiResults = MockWifi.reading();
    list.push(current);
    for (let i = 0; i < 4; i++) {
      const other: WifiResults = emptyWifiResults();
      other.ssid = `Neighbour ${i + 1}`;
      other.bssid = `02000000000${i}`;
      other.rssi = -60 - i * 6;
      other.signalStrength = rssiToPercentage(other.rssi);
      other.channel = 6;
      other.band = 2.4;
      other.channelWidth = 20;
      other.security = 'WPA2 Personal';
      list.push(other);
    }
    return list;
  }
}
