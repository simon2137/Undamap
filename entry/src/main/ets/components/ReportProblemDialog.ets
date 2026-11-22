/**
 * ReportProblemDialog.ets - "Report a problem": shows exactly what would be
 * shared (the diagnostics, redacted), then opens a prefilled GitHub issue in
 * the browser or copies the text. Nothing is sent from here.
 * Ported from reference/upstream/src/components/help/ReportProblemDialog.tsx
 * and src/lib/diagnostics.ts (§4.3, §4.3.1, §4.3.2).
 *
 * The web app asks the server for the report (GET /api/diagnostics); the port
 * has no server, so the same lines are collected here from AppStore. The
 * report keeps the web app's shape and redaction rules: no SSID, BSSID or IP
 * address, and the speed test server becomes <host-1> while network details
 * are hidden (the switch starts off).
 */
import { common } from '@kit.AbilityKit';
import { pasteboard, deviceInfo } from '@kit.BasicServicesKit';
import { openUrl } from '../common/Files';
import { getLogger } from '../common/Log';
import { withAlpha, RADIUS_MD } from '../common/Theme';
import { AppStore } from '../store/AppStore';
import { AppStatus, MeasurementJobStatus, SurveyDocument, SurveyPoint } from '../model/Types';
import { hasSpeedData } from '../model/ServerAddress';
import { AppButton, AppSwitch, ModalFrame, TEXT_SM, TEXT_XS, palette } from './Ui';

const logger = getLogger('report');

/* diagnostics.ts */
const REPO_URL: string = 'https://github.com/hnykda/wifi-heatmapper';
const ISSUE_TEMPLATE: string = 'bug_report.yml';
const ISSUE_URL_MAX_LENGTH: number = 7500;
const PASTE_HINT: string = 'Paste the copied diagnostics here.';
const PROBLEM_MAX_LENGTH: number = 2000;
const COPY_PATH: string =
  'M10 8h10a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H10a2 2 0 0 1-2-2V10a2 2 0 0 1 2-2z' +
  'M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2';

/** What the dialog shows: diagnostics.ts' DiagnosticsReport. */
interface DiagnosticsReport {
  networkHidden: boolean;
  version: string;
  os: string;
  runMode: string;
  wifiMethod: string;
  problem: string | null;
  /** the facts, one per line, no log */
  summary: string;
  logExcerpt: string;
  logLineCount: number;
  /** everything shared: summary, then the log */
  text: string;
}

/** diagnostics.ts' IssueLink. */
interface IssueLink {
  url: string;
  /** false: the diagnostics were too long, the link says to paste them */
  complete: boolean;
}

interface QueryParam {
  key: string;
  value: string;
}

/** Newlines inside a value are collapsed to one space, as upstream does. */
function oneLine(value: string): string {
  return value.replace(/\s*\n\s*/g, ' ');
}

/** The app's mock mode (the scanner reads it from AppStorage, too). */
function isMockMode(): boolean {
  return AppStorage.get<boolean>('mockMode') ?? AppStore.status.mockMode;
}

/** The one way this app reads Wi-Fi (`wifiScanner.ts` has several). */
function wifiMethodName(): string {
  if (isMockMode()) {
    return 'mock (synthetic readings)';
  }
  return 'the HarmonyOS WLAN API (wifiManager)';
}

/**
 * `Wi-Fi reading`: the method, or - before the first reading - what it will
 * use (`diagnostics.ts:102-105`). A survey with points has been read; the
 * port does not record which call answered, and only has one.
 */
function wifiReadingLine(doc: SurveyDocument | null): string {
  const method: string = wifiMethodName();
  if (doc !== null && doc.surveyPoints.length > 0) {
    return method;
  }
  return `not read yet (expected: ${method})`;
}

/** `diagnostics.ts:120`: `${osName} (${platform} ${osRelease}, ${arch})`. */
function osLine(): string {
  const status: AppStatus = AppStore.status;
  let name: string = status.osName;
  try {
    const model: string = deviceInfo.marketName !== '' ? `${deviceInfo.marketName} ` : '';
    name = `${model}${status.osName} ${deviceInfo.osFullName}`;
  } catch (e) {
    name = status.osName;
  }
  const release: string = status.osRelease !== '' ? ` ${status.osRelease}` : '';
  return `${name} (${status.platform}${release})`;
}

/**
 * `runMode()` of diagnostics-server.ts ("desktop app", "Docker", …). This
 * build only runs as the HarmonyOS app.
 */
function runMode(): string {
  const mode: string = 'HarmonyOS app';
  return isMockMode() ? `${mode}, mock mode` : mode;
}

/** buildDiagnostics() (`diagnostics.ts:112-202`), minus the server. */
function buildDiagnostics(hideNetwork: boolean, problem: string): DiagnosticsReport {
  const status: AppStatus = AppStore.status;
  const os: string = osLine();
  const mode: string = runMode();
  const doc: SurveyDocument | null = AppStore.doc;
  const wifiMethod: string = wifiReadingLine(doc);
  const problemText: string | null =
    problem !== '' ? oneLine(problem).slice(0, PROBLEM_MAX_LENGTH).trim() : null;

  const lines: string[] = [];
  lines.push(`App version: ${status.version}`);
  lines.push(`Operating system: ${os}`);
  lines.push(`Runs as: ${mode}`);
  lines.push(`Wi-Fi reading: ${wifiMethod}`);
  lines.push(`iperf3: ${status.iperf3Version !== null ? status.iperf3Version : 'not installed'}`);

  if (doc !== null) {
    let points: number = 0;
    let speedPoints: number = 0;
    for (const point of doc.surveyPoints) {
      const surveyPoint: SurveyPoint = point;
      points += 1;
      if (hasSpeedData(surveyPoint)) {
        speedPoints += 1;
      }
    }
    const server: string = hideNetwork
      ? '<host-1>'
      : (doc.iperfServerAdrs !== '' ? doc.iperfServerAdrs : 'not set');
    lines.push(doc.measureSpeed
      ? `Measuring: Signal and speed (server ${server}, ${doc.testDuration} s, ` +
        `${doc.udpTests === false ? 'TCP only' : 'TCP and UDP'})`
      : 'Measuring: Signal only');
    lines.push(doc.measureSpeed
      ? `Survey points: ${points} (${speedPoints} with speed)`
      : `Survey points: ${points}`);
  } else {
    lines.push('Measuring: unknown (no survey open)');
  }

  const job: MeasurementJobStatus | null = AppStore.job;
  if (job === null || (job.state !== 'done' && job.state !== 'error' && job.state !== 'cancelled')) {
    lines.push('Last measurement: none since the app started');
  } else if (job.state === 'done') {
    lines.push(`Last measurement: worked at ${job.startedAt}`);
  } else {
    const reason: string = job.error !== undefined && job.error !== '' ? job.error : 'no reason given';
    lines.push(`Last measurement: failed at ${job.startedAt}: ${reason}`);
  }

  if (problemText !== null) {
    lines.push(`Problem shown: ${problemText}`);
  }
  lines.push(`Data folder: ${status.dataDir}`);
  lines.push(`Network names and addresses: ${hideNetwork ? 'hidden' : 'included'}`);
  lines.push(`Generated: ${new Date().toISOString()}`);

  const summary: string = lines.join('\n');
  return {
    networkHidden: hideNetwork,
    version: status.version,
    os: os,
    runMode: mode,
    wifiMethod: wifiMethod,
    problem: problemText,
    summary: summary,
    logExcerpt: '',
    logLineCount: 0,
    text: `${summary}\n\nRecent log: empty`,
  };
}

/** slice() that never leaves half of a surrogate pair. */
function safeSlice(value: string, end: number): string {
  const cut: string = value.slice(0, end);
  return /[\uD800-\uDBFF]$/.test(cut) ? cut.slice(0, -1) : cut;
}

/** `Problem: {first line, <= 80 chars, else 79 + "…"}`. */
function issueTitle(problem: string | null): string {
  if (problem === null || problem === '') {
    return '';
  }
  const first: string = problem.split('\n')[0].trim();
  const short: string = first.length > 80 ? `${safeSlice(first, 79).trim()}…` : first;
  return `Problem: ${short}`;
}

function encodeQuery(params: QueryParam[]): string {
  const parts: string[] = [];
  for (const param of params) {
    if (param.value === '') {
      continue;
    }
    parts.push(`${encodeURIComponent(param.key)}=${encodeURIComponent(param.value)}`);
  }
  return parts.join('&');
}

/** The fields of .github/ISSUE_TEMPLATE/bug_report.yml, in upstream order. */
function issueFields(diagnostics: string, report: DiagnosticsReport): QueryParam[] {
  const params: QueryParam[] = [];
  params.push({ key: 'template', value: ISSUE_TEMPLATE });
  const title: string = issueTitle(report.problem);
  if (title !== '') {
    params.push({ key: 'title', value: title });
  }
  if (report.problem !== null && report.problem !== '') {
    params.push({ key: 'what-happened', value: `The app said:\n\n${report.problem}\n\n` });
  }
  params.push({ key: 'version', value: report.version });
  params.push({ key: 'os', value: report.os });
  params.push({ key: 'run-mode', value: report.runMode });
  params.push({ key: 'wifi-method', value: report.wifiMethod });
  params.push({ key: 'diagnostics', value: diagnostics });
  return params;
}

/**
 * buildIssueUrl() (`diagnostics.ts:237-293`): the whole report if the link
 * stays under 7500 characters, otherwise the summary plus the paste request
 * (`complete: false`, which shows the "too long" note).
 */
function buildIssueUrl(report: DiagnosticsReport): IssueLink {
  const base: string = `${REPO_URL}/issues/new?`;
  const full: string = base + encodeQuery(issueFields(report.text, report));
  if (full.length <= ISSUE_URL_MAX_LENGTH) {
    return { url: full, complete: true };
  }
  const short: string = `${report.summary}\n\n${PASTE_HINT}`;
  let url: string = base + encodeQuery(issueFields(short, report));
  if (url.length <= ISSUE_URL_MAX_LENGTH) {
    return { url: url, complete: false };
  }
  url = base + encodeQuery(issueFields(report.summary, report));
  if (url.length <= ISSUE_URL_MAX_LENGTH) {
    return { url: url, complete: false };
  }
  return { url: base + encodeQuery(issueFields('', report)), complete: false };
}

@Component
export struct ReportProblemDialog {
  @Prop @Watch('onVisibleChanged') visible: boolean = false;
  /** the error the app showed, when the report starts from one */
  @Prop problem: string = '';
  onClose: () => void = () => {};

  @State private report: DiagnosticsReport | null = null;
  @State private includeNetwork: boolean = false;
  @State private loadError: string = '';
  @State private copiedOk: boolean = false;
  @State private copyFailed: boolean = false;
  @StorageLink('rev') @Watch('onDataChanged') rev: number = 0;

  aboutToAppear(): void {
    if (this.visible) {
      this.open();
    }
  }

  /** A measurement or a point change while the dialog is open: refresh it. */
  private onDataChanged(): void {
    if (this.visible) {
      this.collect();
    }
  }

  private onVisibleChanged(): void {
    if (this.visible) {
      this.open();
    } else {
      this.report = null;
      this.loadError = '';
      this.copiedOk = false;
      this.copyFailed = false;
    }
  }

  /** Every open starts with the network switch off and a fresh report. */
  private open(): void {
    this.includeNetwork = false;
    this.copiedOk = false;
    this.copyFailed = false;
    this.collect();
  }

  private collect(): void {
    try {
      this.report = buildDiagnostics(!this.includeNetwork, this.problem);
      this.loadError = '';
    } catch (e) {
      this.report = null;
      this.loadError = e instanceof Error ? e.message : 'unknown error';
    }
  }

  private copyDiagnostics(): void {
    const report: DiagnosticsReport | null = this.report;
    if (report === null) {
      return;
    }
    const data: pasteboard.PasteData =
      pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, report.text);
    pasteboard.getSystemPasteboard().setData(data)
      .then(() => {
        this.copiedOk = true;
        this.copyFailed = false;
        AppStore.toast('Copied');
      })
      .catch((err: Error) => {
        this.copiedOk = false;
        this.copyFailed = true;
        logger.warn(`Copying the diagnostics failed: ${err.message}`);
      });
  }

  private openIssue(): void {
    const report: DiagnosticsReport | null = this.report;
    if (report === null) {
      return;
    }
    const link: IssueLink = buildIssueUrl(report);
    if (!link.complete) {
      // the link only has the summary: put the rest on the clipboard
      this.copyDiagnostics();
    }
    openUrl(getContext(this) as common.UIAbilityContext, link.url);
  }

  /** "What will be shared · details and the last {n} log lines". */
  private sharedDetail(): string {
    const report: DiagnosticsReport | null = this.report;
    if (report === null) {
      return '';
    }
    return ` · details and the last ${report.logLineCount} log lines`;
  }

  private tooLong(): boolean {
    const report: DiagnosticsReport | null = this.report;
    if (report === null) {
      return false;
    }
    return !buildIssueUrl(report).complete;
  }

  build() {
    ModalFrame({
      visible: this.visible,
      title: 'Report a problem',
      description: 'Wi-Fi works differently on every system and version. ' +
        'Reports like yours are how we fix it.',
      maxWidth: 672,
      onClose: () => {
        this.onClose();
      },
    }) {
      Column({ space: 16 }) {
        this.networkSwitch()
        this.reportSection()
        if (this.tooLong()) {
          Text('This is too long for a link, so the issue gets a short summary. ' +
            '“Open GitHub issue” copies everything first: paste it where the issue says ' +
            `“${PASTE_HINT}”`)
            .fontSize(TEXT_XS)
            .fontColor(palette().mutedForeground)
            .wordBreak(WordBreak.BREAK_ALL)
        }
        if (this.copyFailed) {
          Text('Could not copy. Select the text above and copy it yourself.')
            .fontSize(TEXT_XS)
            .fontColor(palette().destructive)
        }
        this.footer()
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  /** The "Include network names and addresses" switch and its note. */
  @Builder
  private networkSwitch() {
    Row({ space: 12 }) {
      AppSwitch({
        checked: this.includeNetwork,
        onToggle: (value: boolean) => {
          this.includeNetwork = value;
          this.collect();
        },
      })
      Column({ space: 2 }) {
        Text('Include network names and addresses')
          .fontSize(TEXT_SM)
          .fontWeight(FontWeight.Medium)
          .fontColor(palette().foreground)
        Text('Off: they show as <ssid-1>, <mac-1>, <ip-1>. ' +
          'Your sudo password is never included.')
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  /** "What will be shared" and the preview (or the load error). */
  @Builder
  private reportSection() {
    Column({ space: 6 }) {
      Text() {
        Span('What will be shared')
        Span(this.sharedDetail())
          .fontColor(palette().mutedForeground)
          .fontWeight(FontWeight.Normal)
      }
      .fontSize(TEXT_SM)
      .fontWeight(FontWeight.Medium)
      .fontColor(palette().foreground)
      if (this.loadError !== '') {
        Column({ space: 6 }) {
          Text(`Could not collect the details: ${this.loadError}`)
            .fontSize(TEXT_SM)
            .fontColor(palette().foreground)
          Text('Try again')
            .fontSize(TEXT_SM)
            .fontColor(palette().brand)
            .onClick(() => {
              this.collect();
            })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(12)
        .borderRadius(RADIUS_MD)
        .borderWidth(1)
        .borderColor(palette().border)
      } else {
        Scroll() {
          Text(this.report !== null ? this.report.text : 'Collecting details…')
            .fontSize(TEXT_XS)
            .fontFamily('monospace')
            .fontColor(palette().popoverForeground)
            .width('100%')
            .wordBreak(WordBreak.BREAK_ALL)
            .textAlign(TextAlign.Start)
        }
        .width('100%')
        .constraintSize({ minHeight: 96, maxHeight: 288 })
        .padding(12)
        .backgroundColor(withAlpha(palette().muted, 0.4))
        .borderRadius(RADIUS_MD)
        .borderWidth(1)
        .borderColor(palette().border)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private footer() {
    Column({ space: 12 }) {
      Text('Opens GitHub in your browser. Nothing is sent until you submit it there.')
        .fontSize(TEXT_XS)
        .fontColor(palette().mutedForeground)
      Row({ space: 8 }) {
        AppButton({
          label: this.copiedOk ? 'Copied' : 'Copy diagnostics',
          variant: 'outline',
          small: true,
          iconSymbol: this.copiedOk ? 'sys.symbol.checkmark' : '',
          iconPath: this.copiedOk ? '' : COPY_PATH,
          disabled: this.report === null,
          onTap: () => {
            this.copyDiagnostics();
          },
        })
        AppButton({
          label: 'Open GitHub issue',
          variant: 'default',
          small: true,
          iconSymbol: 'sys.symbol.arrow_up_right_and_square',
          disabled: this.report === null,
          onTap: () => {
            this.openIssue();
          },
        })
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
