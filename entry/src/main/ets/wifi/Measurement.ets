/**
 * Measurement.ets - one measurement, from the click on the floor plan to the
 * saved point. Ported from src/lib/measurement-job.ts and src/lib/iperfRunner.ts:
 * the same sequence, the same progress strings, the same aggregation of the
 * Wi-Fi readings, and the same "saved without speed" warning.
 *
 * There is no server: the job runs in the app and appends the point itself.
 */
import {
  IperfCommands,
  IperfResults,
  IperfTestProperty,
  MeasurementEvent,
  MeasurementFields,
  MeasurementJobStatus,
  NearbyNetwork,
  SurveyDocument,
  SurveyPoint,
  WifiResults,
} from '../model/Types';
import { SurveyStore, MutateResult } from '../store/SurveyStore';
import { AppStore } from '../store/AppStore';
import { WifiScanner } from './WifiScanner';
import { canConnect, iperf3Version, runIperfTest, stopIperfTest } from './Iperf';
import { averageNoise, averageRssi, toMbps } from '../model/Format';
import { getDefaultIperfResults } from '../model/Defaults';
import { addPoint } from '../model/SurveyOps';
import { getIperfCommand } from '../model/Schema';
import { defaultIperfCommands } from '../model/Defaults';
import { parseServerAddress, badAddressReason, unreachableReason, ServerAddress } from '../model/ServerAddress';
import { MEASUREMENT_TIMEOUT_MS } from '../model/Defaults';
import { measuresSpeed } from '../model/Schema';
import { toNearbyNetworks } from '../model/NearbyNetworks';
import { getLogger } from '../common/Log';
import { fill, t } from '../common/I18n';

const logger = getLogger('measurement');

// Functions, not constants: a constant would freeze the language that was
// in force when the module loaded.
function pendingText(): string {
  return t('-/- Mbps');
}
function offText(): string {
  return t('Off');
}
function skippedText(): string {
  return t('Skipped');
}
function iperf3Missing(): string {
  return t('iperf3 is not installed on this computer, so the speed test was skipped. Install iperf3, or switch to signal only in Settings.');
}

interface Display {
  header: string;
  strength: string;
  tcp: string;
  udp: string;
  mode: string;
  /** the scan of access points in range, if the survey scans */
  nearby: string;
  /** why the scan failed */
  nearbyNote: string;
  warning: string;
}

/** What a scan of the access points in range found, or why there is none. */
interface ScanOutcome {
  nearby: NearbyNetwork[] | null;
  reason: string;
}

interface MeasurePlan {
  run: boolean;
  signalOnly: boolean;
  warning: string;
}

interface MeasureResult {
  iperfData: IperfResults | null;
  wifiData: WifiResults | null;
  status: string;
  warning?: string;
  fields?: MeasurementFields;
  /** every access point in range, if the survey scans and the scan worked */
  nearby?: NearbyNetwork[];
}

export class Measurement {
  static running: boolean = false;
  static lastSummary: string = '';

  private static cancelled: boolean = false;
  private static jobId: string = '';
  private static timer: number = -1;
  private static timedOut: boolean = false;

  static start(survey: string, x: number, y: number): void {
    if (Measurement.running || AppStore.doc === null) {
      return;
    }
    Measurement.running = true;
    Measurement.cancelled = false;
    Measurement.timedOut = false;
    Measurement.jobId = `job_${Date.now()}`;
    const job: MeasurementJobStatus = {
      id: Measurement.jobId,
      survey: survey,
      x: x,
      y: y,
      state: 'running',
      startedAt: new Date().toISOString(),
      progress: null,
    };
    AppStore.job = job;
    AppStore.jobDismissed = false;
    AppStore.bump();
    Measurement.publish({ type: 'update', header: t('Starting'), status: '' });
    Measurement.timer = setTimeout((): void => {
      Measurement.timedOut = true;
      Measurement.cancelled = true;
      stopIperfTest();
    }, MEASUREMENT_TIMEOUT_MS);
    Measurement.run(survey, x, y);
  }

  /** Stop the running measurement at once; nothing is saved. */
  static cancel(): void {
    if (!Measurement.running || AppStore.job === null || AppStore.job.state !== 'running') {
      return;
    }
    Measurement.cancelled = true;
    stopIperfTest();
    Measurement.finish('cancelled', { error: t('Measurement cancelled') });
  }

  private static publish(event: MeasurementEvent): void {
    if (AppStore.job === null || AppStore.job.state !== 'running') {
      return;
    }
    event.jobId = Measurement.jobId;
    event.survey = AppStore.job.survey;
    event.x = AppStore.job.x;
    event.y = AppStore.job.y;
    AppStore.job.progress = event;
    AppStore.bump();
  }

  private static finish(
    state: 'done' | 'error' | 'cancelled',
    details: FinishDetails,
  ): void {
    if (AppStore.job === null) {
      return;
    }
    if (AppStore.job.state !== 'running' && AppStore.job.state !== 'saving') {
      return;
    }
    // Translated here: the panel shows the header as it is, and t() has to be
    // called where the string is produced so it follows the chosen language.
    const header: string = state === 'done'
      ? (details.warning !== undefined ? t('Saved without speed') : t('Measurement complete'))
      : (state === 'cancelled' ? t('Cancelled') : t('Error'));
    const status: string = state === 'done'
      ? (AppStore.job.progress !== null ? AppStore.job.progress.status : '')
      : (details.error !== undefined ? details.error : t('The measurement failed.'));
    const event: MeasurementEvent = {
      type: 'done',
      header: header,
      status: status,
      state: state,
    };
    const fields: MeasurementFields | undefined =
      AppStore.job.progress !== null ? AppStore.job.progress.fields : undefined;
    if (fields !== undefined) {
      event.fields = fields;
    }
    if (details.warning !== undefined) {
      event.warning = details.warning;
    }
    if (details.pointId !== undefined) {
      event.pointId = details.pointId;
    }
    AppStore.job.state = state;
    AppStore.job.progress = event;
    AppStore.job.pointId = details.pointId;
    AppStore.job.warning = details.warning;
    AppStore.job.error = details.error;
    if (Measurement.timer !== -1) {
      clearTimeout(Measurement.timer);
      Measurement.timer = -1;
    }
    Measurement.running = false;
    AppStore.bump();
  }

  /* ---------- the measurement itself ---------- */

  private static async run(surveyName: string, x: number, y: number): Promise<void> {
    const doc: SurveyDocument | null = AppStore.doc;
    if (doc === null) {
      Measurement.finish('error', { error: t('There is no survey to measure.') });
      return;
    }
    const settings: PartialHeatmapSettingsLocal = {
      measureSpeed: doc.measureSpeed,
      iperfServerAdrs: doc.iperfServerAdrs,
      testDuration: doc.testDuration,
      udpTests: doc.udpTests,
      scanNearby: doc.scanNearby,
      iperfCommands: doc.iperfCommands,
    };
    let result: MeasureResult;
    try {
      result = await Measurement.runSurveyTests(settings);
    } catch (e) {
      const message: string = e instanceof Error ? e.message : String(e);
      if (Measurement.timedOut) {
        Measurement.finish('error', { error: t('The measurement did not finish in time.') });
      } else if (Measurement.cancelled) {
        Measurement.finish('cancelled', { error: t('Measurement cancelled') });
      } else {
        Measurement.finish('error', { error: message });
      }
      return;
    }
    if (Measurement.timedOut) {
      Measurement.finish('error', { error: t('The measurement did not finish in time.') });
      return;
    }
    if (Measurement.cancelled) {
      Measurement.finish('cancelled', { error: t('Measurement cancelled') });
      return;
    }
    if (result.status !== '') {
      Measurement.finish('error', { error: result.status });
      return;
    }
    if (result.wifiData === null || result.iperfData === null) {
      Measurement.finish('error', { error: t('The measurement returned no data.') });
      return;
    }
    if (AppStore.job !== null) {
      AppStore.job.state = 'saving';
      AppStore.bump();
    }
    const wifiData: WifiResults = result.wifiData;
    const iperfData: IperfResults = result.iperfData;
    const mutated: MutateResult = SurveyStore.mutate(surveyName, (survey: SurveyDocument): SurveyDocument => {
      return addPoint(survey, {
        x: x,
        y: y,
        wifiData: wifiData,
        iperfData: iperfData,
        timestamp: Date.now(),
        isEnabled: true,
        nearby: result.nearby,
      });
    });
    if (mutated.doc === null) {
      Measurement.finish('error', {
        error: fill(t('The measurement could not be saved: {error}'), { 'error': mutated.error }),
      });
      return;
    }
    const points: SurveyPoint[] = mutated.doc.surveyPoints;
    const pointId: string = points.length > 0 ? points[points.length - 1].id : '';
    AppStore.doc = mutated.doc;
    Measurement.lastSummary =
      `Point ${pointId} at (${Math.round(x)}, ${Math.round(y)}), ` +
      `${wifiData.signalStrength}% signal` +
      (iperfData.tcpDownload !== null ? `, ${toMbps(iperfData.tcpDownload.bitsPerSecond)} Mbps down` : '');
    Measurement.finish('done', {
      pointId: pointId,
      warning: result.warning,
    });
  }

  private static async runSurveyTests(settings: PartialHeatmapSettingsLocal): Promise<MeasureResult> {
    // 1. can the Wi-Fi be read?
    const pre = await WifiScanner.preflightSettings();
    if (Measurement.cancelled) {
      throw new Error(t('Measurement cancelled'));
    }
    if (pre.reason !== '') {
      return { iperfData: null, wifiData: null, status: pre.reason };
    }

    // 2. speed test or not
    const plan: MeasurePlan = await Measurement.planSpeedTest(settings);
    if (Measurement.cancelled) {
      throw new Error(t('Measurement cancelled'));
    }
    let runSpeed: boolean = plan.run;
    const mode: string = plan.signalOnly ? 'signal' : 'speed';
    const udpTests: boolean = settings.udpTests !== false;
    const display: Display = {
      header: t('Measurement beginning'),
      strength: '-',
      tcp: mode === 'signal' ? offText() : (plan.warning !== '' ? skippedText() : pendingText()),
      udp: (mode === 'signal' || !udpTests) ? offText() : (plan.warning !== '' ? skippedText() : pendingText()),
      mode: mode,
      nearby: '',
      nearbyNote: '',
      warning: plan.warning,
    };
    Measurement.send(display);

    const server: string = settings.iperfServerAdrs;
    const duration: number = settings.testDuration;
    const commands = settings.iperfCommands !== undefined ? settings.iperfCommands : defaultIperfCommands();
    const iperfData: IperfResults = getDefaultIperfResults();
    const strengths: number[] = [];
    const rssis: number[] = [];
    const noises: (number | null | undefined)[] = [];

    let measuringHeader: string = t('Measuring Wi-Fi');
    display.header = measuringHeader;

    const readWifi = async (): Promise<WifiResults> => {
      const response = await WifiScanner.getWifi();
      if (Measurement.cancelled) {
        throw new Error(t('Measurement cancelled'));
      }
      if (response.reason !== '' || response.SSIDs.length === 0) {
        throw new Error(response.reason !== '' ? response.reason : t('No Wi-Fi information returned.'));
      }
      const reading: WifiResults = response.SSIDs[0];
      strengths.push(reading.signalStrength);
      rssis.push(reading.rssi);
      noises.push(reading.noise);
      display.strength = String(Measurement.average(strengths));
      Measurement.send(display);
      return reading;
    };

    const speedTest = async (down: boolean, udp: boolean): Promise<IperfTestProperty | null> => {
      if (!runSpeed) {
        return null;
      }
      display.header = udp
        ? t(down ? 'Testing download speed (UDP)' : 'Testing upload speed (UDP)')
        : t(down ? 'Testing download speed' : 'Testing upload speed');
      Measurement.send(display);
      try {
        const address: ServerAddress | null = parseServerAddress(server);
        if (address === null) {
          throw new Error(fill(t('Invalid speed test server "{address}"'), { 'address': server }));
        }
        const test: string = `${udp ? 'udp' : 'tcp'}${down ? 'Download' : 'Upload'}`;
        const port: number = address.port === null ? 5201 : address.port;
        return await runIperfTest(
          address.host,
          port,
          duration,
          down,
          udp,
          getIperfCommand(commands, test),
        );
      } catch (e) {
        if (Measurement.cancelled) {
          throw new Error(t('Measurement cancelled'));
        }
        const message: string = e instanceof Error ? e.message : String(e);
        logger.warn(`Speed test failed: ${message}`);
        runSpeed = false;
        display.warning = fill(t('The speed test failed ({error}). The signal reading was saved without speed.'),
          { 'error': Measurement.firstLine(message) });
        return null;
      } finally {
        display.header = measuringHeader;
      }
    };

    const runPair = async (udp: boolean): Promise<string> => {
      if (!runSpeed) {
        await Measurement.delay(300);
        return plan.signalOnly ? offText() : skippedText();
      }
      const down: IperfTestProperty | null = await speedTest(true, udp);
      const up: IperfTestProperty | null = await speedTest(false, udp);
      if (down !== null) {
        if (udp) {
          iperfData.udpDownload = down;
        } else {
          iperfData.tcpDownload = down;
        }
      }
      if (up !== null) {
        if (udp) {
          iperfData.udpUpload = up;
        } else {
          iperfData.tcpUpload = up;
        }
      }
      if (down === null || up === null) {
        return skippedText();
      }
      return `${toMbps(down.bitsPerSecond)} / ${toMbps(up.bitsPerSecond)} Mbps`;
    };

    // The scan first: it takes the radio off its channel for a few seconds,
    // which would slow a speed test down. A failed scan is a warning; the
    // point is still saved, without the scan (lib/iperfRunner.ts upstream).
    let nearby: NearbyNetwork[] | undefined = undefined;
    if (settings.scanNearby === true) {
      display.header = t('Scanning access points');
      display.nearby = 'Scanning';
      Measurement.send(display);
      const scan = await Measurement.scanNearby();
      if (Measurement.cancelled) {
        throw new Error(t('Measurement cancelled'));
      }
      if (scan.nearby === null) {
        logger.warn(`Scan of access points failed: ${scan.reason}`);
        display.nearby = 'Failed';
        display.nearbyNote = scan.reason;
      } else {
        nearby = scan.nearby;
        display.nearby = `${nearby.length} access point${nearby.length === 1 ? '' : 's'}`;
      }
      display.header = measuringHeader;
      Measurement.send(display);
    }

    const before: WifiResults = await readWifi();
    const ssidName: string = before.ssid !== undefined ? before.ssid : '';
    if (ssidName !== '' && ssidName.indexOf('redacted') === -1) {
      measuringHeader = fill(t('Measuring Wi-Fi ({ssid})'), { 'ssid': ssidName });
      display.header = measuringHeader;
    }

    display.tcp = await runPair(false);
    Measurement.send(display);

    await readWifi();

    if (udpTests) {
      display.udp = await runPair(true);
      Measurement.send(display);
    }

    const after: WifiResults = await readWifi();

    if (before.bssid !== after.bssid || before.ssid !== after.ssid ||
      before.band !== after.band || before.channel !== after.channel) {
      throw new Error(t('Wi-Fi connection changed during the measurement (different access point, band or channel). Stay in one place and try again.'));
    }

    display.header = t('Saving');
    Measurement.send(display);

    const strength: number = Measurement.average(strengths);
    const result: WifiResults = {
      ssid: before.ssid,
      bssid: before.bssid,
      rssi: averageRssi(rssis, strength),
      signalStrength: strength,
      channel: before.channel,
      security: before.security,
      txRate: before.txRate,
      phyMode: before.phyMode,
      channelWidth: before.channelWidth,
      band: before.band,
      currentSSID: before.currentSSID,
      strongestSSID: before.strongestSSID,
      noise: averageNoise(noises),
    };
    const fields: MeasurementFields = Measurement.eventFields(display);
    const out: MeasureResult = {
      iperfData: iperfData,
      wifiData: result,
      status: '',
      fields: fields,
    };
    if (display.warning !== '') {
      out.warning = display.warning;
    }
    if (nearby !== undefined) {
      out.nearby = nearby;
    }
    return out;
  }

  /* ---------- scanning the access points in range ---------- */

  /**
   * Scan for every access point in range (a few seconds): the entries to
   * save, or why there are none (scanNearby() in lib/iperfRunner.ts).
   */
  private static async scanNearby(): Promise<ScanOutcome> {
    const scan = await WifiScanner.scanWifi(true);
    if (Measurement.cancelled) {
      throw new Error(t('Measurement cancelled'));
    }
    if (scan.reason !== '') {
      return { nearby: null, reason: scan.reason };
    }
    const nearby: NearbyNetwork[] = toNearbyNetworks(scan.SSIDs);
    if (nearby.length > 0) {
      return { nearby: nearby, reason: '' };
    }
    return {
      nearby: null,
      reason: scan.SSIDs.length > 0
        ? t('The scan found networks, but the system hides their addresses.')
        : t('The scan found no networks.'),
    };
  }

  /* ---------- speed test planning ---------- */

  private static async planSpeedTest(settings: PartialHeatmapSettingsLocal): Promise<MeasurePlan> {
    if (!measuresSpeed(settings.measureSpeed, settings.iperfServerAdrs)) {
      return { run: false, signalOnly: true, warning: '' };
    }
    const skip = (warning: string): MeasurePlan => {
      return { run: false, signalOnly: false, warning: warning };
    };
    const address: ServerAddress | null = parseServerAddress(settings.iperfServerAdrs);
    if (address === null) {
      return skip(
        `${badAddressReason(settings.iperfServerAdrs)} ${t('The speed test was skipped. Set the server in Settings, or switch to signal only.')}`,
      );
    }
    if (!(settings.testDuration > 0)) {
      return skip(t('The speed test duration must be at least 1 second. The speed test was skipped.'));
    }
    if (iperf3Version() === null) {
      return skip(iperf3Missing());
    }
    const port: number = address.port === null ? 5201 : address.port;
    const reachable: boolean = await canConnect(address.host, port, 2000);
    if (!reachable) {
      return skip(`${unreachableReason(settings.iperfServerAdrs)} ${t('The speed test was skipped.')}`);
    }
    return { run: true, signalOnly: false, warning: '' };
  }

  /* ---------- progress helpers ---------- */

  private static eventFields(display: Display): MeasurementFields {
    const strength: string = display.strength === '-' ? display.strength : `${display.strength}%`;
    const fields: MeasurementFields = {
      strength: strength,
      tcp: display.tcp,
      udp: display.udp,
      mode: display.mode,
    };
    if (display.nearby !== '') {
      fields.nearby = display.nearby;
    }
    if (display.nearbyNote !== '') {
      fields.nearbyNote = display.nearbyNote;
    }
    return fields;
  }

  private static send(display: Display): void {
    if (Measurement.cancelled) {
      return;
    }
    const fields: MeasurementFields = Measurement.eventFields(display);
    const event: MeasurementEvent = {
      type: 'update',
      header: display.header,
      status: `Signal strength: ${fields.strength}\nSpeed: ${display.tcp}\nUDP: ${display.udp}`,
      fields: fields,
    };
    if (display.warning !== '') {
      event.warning = display.warning;
    }
    Measurement.publish(event);
  }

  private static average(values: number[]): number {
    if (values.length === 0) {
      return 0;
    }
    let sum: number = 0;
    for (const v of values) {
      sum += v;
    }
    return Math.round(sum / values.length);
  }

  private static firstLine(text: string): string {
    const index: number = text.indexOf('\n');
    return (index === -1 ? text : text.substring(0, index)).trim();
  }

  private static delay(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(resolve, ms);
    });
  }
}

interface FinishDetails {
  pointId?: string;
  warning?: string;
  error?: string;
}

interface PartialHeatmapSettingsLocal {
  measureSpeed: boolean;
  iperfServerAdrs: string;
  testDuration: number;
  udpTests: boolean;
  /** each spot also records every access point in range */
  scanNearby: boolean;
  iperfCommands: IperfCommands;
}

