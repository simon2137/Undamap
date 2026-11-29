/**
 * SpeedSettings.ets - the "Measurement" section's speed test: what to
 * measure, the iperf3 server and its connection check, the three-item setup
 * checklist, the test duration, the fixed-rate (UDP) tests and the extra
 * iperf3 options (collapsed).
 *
 * Ported from src/components/SpeedSettings.tsx. The port has no iperf3
 * binary: the app talks to the server with its own client, so the "installed"
 * line reports whether that client is available
 * (AppStatus.iperf3Version, null when it is not).
 */
import { socket } from '@kit.NetworkKit';
import { LengthMetrics } from '@kit.ArkUI';
import { IperfCommands, SettingsPatch } from '../model/Types';
import { DEFAULT_IPERF_PORT, defaultIperfCommands } from '../model/Defaults';
import { formatArgs, iperfArgsProblem, splitArgs } from '../model/IperfCommands';
import { parseServerAddress, ServerAddress, unreachableReason } from '../model/ServerAddress';
import { AppStore } from '../store/AppStore';
import { RADIUS_MD, withAlpha } from '../common/Theme';
import {
  CABLE,
  CHECK,
  CHEVRON_DOWN,
  CIRCLE_HELP,
  LOADER_CIRCLE,
  PLUG_ZAP,
  ROTATE_CCW,
  X,
} from '../common/Icons';
import {
  AppButton,
  AppIcon,
  AppInput,
  AppSwitch,
  FormRow,
  NumberField,
  palette,
  TEXT_SM,
  TEXT_XS,
} from '../components/Ui';

const CONNECT_TIMEOUT_MS: number = 2000;
const MONO_FONT: string = 'monospace';

const IPERF_HELP: string =
  'Extra iperf3 options for this test, separated by spaces, for example -P 4 for four parallel streams. The server, port and duration come from the settings above. See https://iperf.fr/iperf-doc.php for the options.';
const SCAN_HELP: string =
  'The signal reading is from the one access point this computer is connected to. With this on, each spot also records every access point in range, on every band, so the Heat maps tab can show what each of them covers. Adds about 5 seconds per spot. Leave it off for a home with one router.';
const UDP_HELP: string =
  '-b 100M caps the fixed-rate (UDP) tests at 100 Mbps, which is safe on most networks. If your UDP results sit at exactly 100 Mbps, raise it (for example -b 500M).';
const SERVER_HELP: string =
  'The address of a second computer on your network that runs `iperf3 -s`, e.g. 192.168.1.10, 192.168.1.10:5201, nas.local or [fe80::1]:5201. The port defaults to 5201.';
const DURATION_HELP: string =
  'Each spot tests download and upload speed. A connection takes a second or two to reach full speed, so 5 seconds per test (the default) gives steady numbers; 3 is the least that does.';
const UDP_ROW_HELP: string =
  "Also send at a fixed rate (UDP) in both directions and record jitter and lost packets, which matter for calls and games. Doubles the time per spot; download and upload speed don't need it.";

/** A copy of an option list (never hand the survey's array to a control). */
function copyArgs(args: string[]): string[] {
  const out: string[] = [];
  for (const arg of args) {
    out.push(arg);
  }
  return out;
}

/** The comparison key of an option list, for "did the saved value change?". */
function argsSignature(args: string[]): string {
  return args.join('\u0001');
}

/**
 * Is the speed test server reachable? A plain TCP connect to host:port,
 * given up after 2 s. There is no iperf3 binary to ask.
 */
function canConnect(host: string, port: number): Promise<boolean> {
  return new Promise<boolean>((resolve: (reached: boolean) => void) => {
    let settled: boolean = false;
    let timer: number = -1;
    const client: socket.TCPSocket = socket.constructTCPSocketInstance();
    const finish = (reached: boolean): void => {
      if (settled) {
        return;
      }
      settled = true;
      if (timer !== -1) {
        clearTimeout(timer);
      }
      client.close().then(() => {
      }).catch(() => {
      });
      resolve(reached);
    };
    timer = setTimeout(() => {
      finish(false);
    }, CONNECT_TIMEOUT_MS);
    const address: socket.NetAddress = { address: host, port: port };
    const options: socket.TCPConnectOptions = { address: address, timeout: CONNECT_TIMEOUT_MS };
    client.connect(options).then(() => {
      finish(true);
    }).catch(() => {
      finish(false);
    });
  });
}

/** The fixed part of a test's command, around the extra options. */
function fixedPart(test: string): string {
  let before: string = 'iperf3 -c <server> -t <duration>';
  if (test.endsWith('Download')) {
    before += ' -R';
  }
  if (test.startsWith('udp')) {
    before += ' -u';
  }
  return before;
}

/** Is the address this computer (so the test would stay on the machine)? */
function isLocalAddress(parsed: ServerAddress): boolean {
  return /^(localhost|127\.|::1$)/i.test(parsed.host.toLowerCase());
}

@Component
export struct SpeedSettings {
  @StorageLink('rev') @Watch('onStoreChanged') rev: number = 0;

  @State private checking: boolean = false;
  /** the address the last connection test was made for */
  @State private checkedAddress: string = '';
  @State private checkedReachable: boolean = false;
  @State private checkedReason: string = '';
  @State private advancedOpen: boolean = false;
  @State private serverDraft: string = '';
  private serverSeeded: string = '';
  private serverTimer: number = -1;

  /** Seed the server field from the survey, once per stored value. */
  private seedServerDraft(): void {
    const stored: string = this.serverAddress();
    if (stored !== this.serverSeeded) {
      this.serverSeeded = stored;
      this.serverDraft = stored;
    }
  }

  private scheduleServerCommit(): void {
    if (this.serverTimer !== -1) {
      clearTimeout(this.serverTimer);
    }
    this.serverTimer = setTimeout((): void => {
      this.serverTimer = -1;
      this.commitServer();
    }, 600);
  }

  private commitServer(): void {
    const value: string = this.serverDraft.trim();
    if (value !== this.serverSeeded) {
      this.serverSeeded = value;
      AppStore.patchSettings({ iperfServerAdrs: value });
      AppStore.flushSettings();
    }
  }

  build() {
    Column({ space: 20 }) {
      this.measureMode()
      this.scanRow()
      if (this.rev >= 0 && this.measureSpeed()) {
        this.serverRow()
        this.checklist()
        this.durationRow()
        this.udpRow()
        this.advancedRow()
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  /* ---------- what to measure ---------- */

  aboutToAppear(): void {
    this.seedServerDraft();
  }

  onStoreChanged(): void {
    this.seedServerDraft();
  }

  @Builder
  measureMode() {
    Column({ space: 6 }) {
      Text('What to measure')
        .fontSize(TEXT_SM)
        .fontWeight(FontWeight.Medium)
        .fontColor(palette().foreground)
      // The web app uses grid sm:grid-cols-2, whose items stretch to the
      // height of the tallest one. Flex with ItemAlign.Stretch does that: the
      // line takes the height of the taller card and both cards fill it. The
      // cards must stay direct children with no height of their own - a
      // layoutWeight or height('100%') inside makes them grow to the whole
      // remaining page instead.
      Flex({
        direction: FlexDirection.Row,
        alignItems: ItemAlign.Stretch,
        space: { main: LengthMetrics.vp(8) },
      }) {
        ModeOption({
          checked: !this.measureSpeed(),
          title: 'Signal only',
          body: 'Nothing to set up. About 2 seconds per spot. Shows where the signal is weak.',
          onSelect: () => {
            this.setMeasureSpeed(false);
          },
        })
          .flexGrow(1)
          .flexBasis(0)

        ModeOption({
          checked: this.measureSpeed(),
          title: 'Signal and speed',
          body: 'Needs iperf3 here and on a second computer, wired to the router. About 6 to 10 seconds per spot. Shows the speed you actually get.',
          onSelect: () => {
            this.setMeasureSpeed(true);
          },
        })
          .flexGrow(1)
          .flexBasis(0)
      }
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  /* ---------- the server ---------- */

  @Builder
  serverRow() {
    Column({ space: 6 }) {
      FormRow({
        label: 'Speed test server (uses iperf3)',
        help: SERVER_HELP,
      }) {
        this.serverField()
      }
      if (this.serverHint() !== '') {
        Text(this.serverHint())
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  serverField() {
    // The web app wraps the input and the button in a max-w-xl (576px)
    // row, the input itself capped at max-w-sm (384px).
    Row({ space: 8 }) {
      Column() {
        TextInput({ text: this.serverDraft, placeholder: '192.168.1.10' })
          .height(36)
          .width('100%')
          .fontSize(TEXT_SM)
          .fontColor(palette().foreground)
          .placeholderColor(palette().mutedForeground)
          .backgroundColor(palette().surface)
          .borderRadius(RADIUS_MD)
          .borderWidth(1)
          .borderColor(palette().input)
          .padding({ left: 12, right: 12 })
          .onChange((value: string) => {
            this.serverDraft = value;
            this.scheduleServerCommit();
          })
          .onSubmit(() => {
            this.commitServer();
          })
          .onBlur(() => {
            this.commitServer();
          })
      }
      .width(384)
      AppButton({
        label: 'Test connection',
        variant: 'outline',
        small: true,
        iconPath: this.checking ? LOADER_CIRCLE : PLUG_ZAP,
        iconSize: 14,
        disabled: !this.addressParses() || this.checking,
        onTap: () => {
          this.testConnection();
        },
      })
    }
    .width('100%')
    .constraintSize({ maxWidth: 576 })
  }

  /* ---------- the setup checklist ---------- */

  @Builder
  checklist() {
    Column({ space: 8 }) {
      ChecklistItem({
        state: this.iperf3State(),
        title: 'iperf3 installed on this computer',
        detail: this.iperf3Detail(),
      })
      ChecklistItem({
        state: this.serverState(),
        title: 'Speed test server answers',
        detail: this.serverDetail(),
      })
      ChecklistItem({
        state: 'advice',
        title: 'Server wired to the router',
        detail: 'Connect the server with a cable. Over Wi-Fi it shares the air with this laptop, and the result is roughly halved.',
      })
    }
    .width('100%')
    .constraintSize({ maxWidth: 576 })
    .padding(12)
    .backgroundColor(palette().surface)
    .borderRadius(RADIUS_MD)
    .borderWidth(1)
    .borderColor(palette().border)
    .alignItems(HorizontalAlign.Start)
  }

  /* ---------- scanning every access point ---------- */

  private scanNearby(): boolean {
    const doc = AppStore.doc;
    return doc !== null ? doc.scanNearby : false;
  }

  private setScanNearby(on: boolean): void {
    const patch: SettingsPatch = { scanNearby: on };
    AppStore.patchSettings(patch);
  }

  @Builder
  scanRow() {
    Column({ space: 6 }) {
      FormRow({
        label: 'Scan all access points',
        help: SCAN_HELP,
      }) {
        this.scanField()
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  scanField() {
    Row({ space: 10 }) {
      AppSwitch({ checked: this.scanNearby(), onToggle: (on: boolean) => {
        this.setScanNearby(on);
      } })
      Text(this.scanNearby() ? 'Scanned at each spot' : 'Not scanned')
        .fontSize(TEXT_SM)
        .fontColor(palette().foreground)
        .onClick(() => {
          this.setScanNearby(!this.scanNearby());
        })
    }
  }

  /* ---------- test duration ---------- */

  @Builder
  durationRow() {
    Column({ space: 6 }) {
      FormRow({
        label: 'Test duration (seconds)',
        help: DURATION_HELP,
      }) {
        this.durationField()
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  durationField() {
    Column() {
      NumberField({
        value: this.testDuration(),
        min: 1,
        max: 60,
        step: 1,
        onCommit: (value: number) => {
          this.setDuration(value);
        },
      })
    }
    .width(128)
  }

  /* ---------- fixed-rate (UDP) tests ---------- */

  @Builder
  udpRow() {
    Column({ space: 6 }) {
      FormRow({
        label: 'Jitter and lost packets',
        help: UDP_ROW_HELP,
      }) {
        this.udpField()
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  udpField() {
    Row({ space: 10 }) {
      AppSwitch({ checked: this.udpTests(), onToggle: (on: boolean) => {
        this.setUdpTests(on);
      } })
      Text(this.udpTests() ? 'Measured (UDP tests on)' : 'Not measured')
        .fontSize(TEXT_SM)
        .fontColor(palette().foreground)
        .onClick(() => {
          this.setUdpTests(!this.udpTests());
        })
    }
  }

  /* ---------- advanced: iperf3 options ---------- */

  @Builder
  advancedRow() {
    // The web app caps the accordion at max-w-xl (576px); its trigger is
    // py-1 with the chevron pushed to the far right.
    Column({ space: 12 }) {
      Row() {
        Text('Advanced: iperf3 options')
          .fontSize(TEXT_SM)
          .fontWeight(FontWeight.Medium)
          .fontColor(palette().foreground)
          .layoutWeight(1)
        Row() {
          AppIcon({ path: CHEVRON_DOWN, iconSize: 16, color: palette().mutedForeground })
        }
        .rotate({ angle: this.advancedOpen ? 180 : 0 })
      }
      .width('100%')
      .padding({ top: 4, bottom: 4 })
      .onClick(() => {
        this.advancedOpen = !this.advancedOpen;
      })

      if (this.advancedOpen) {
        Column({ space: 16 }) {
          Text() {
            Span('Extra options added to the iperf3 command of each test. The fixed-rate (UDP) tests are capped at 100 Mbps by ')
            Span('-b 100M').fontFamily(MONO_FONT)
            Span('.')
          }
          .fontSize(TEXT_SM)
          .fontColor(palette().mutedForeground)
          .width('100%')

          IperfOptionsField({
            test: 'tcpDownload',
            label: 'Download (TCP)',
            help: IPERF_HELP,
            value: this.argsFor('tcpDownload'),
            onChange: (args: string[]) => {
              this.setOptions('tcpDownload', args);
            },
          })
          IperfOptionsField({
            test: 'tcpUpload',
            label: 'Upload (TCP)',
            help: IPERF_HELP,
            value: this.argsFor('tcpUpload'),
            onChange: (args: string[]) => {
              this.setOptions('tcpUpload', args);
            },
          })
          IperfOptionsField({
            test: 'udpDownload',
            label: 'Fixed-rate download (UDP)',
            help: UDP_HELP,
            value: this.argsFor('udpDownload'),
            onChange: (args: string[]) => {
              this.setOptions('udpDownload', args);
            },
          })
          IperfOptionsField({
            test: 'udpUpload',
            label: 'Fixed-rate upload (UDP)',
            help: UDP_HELP,
            value: this.argsFor('udpUpload'),
            onChange: (args: string[]) => {
              this.setOptions('udpUpload', args);
            },
          })

          AppButton({
            label: 'Reset options to defaults',
            variant: 'ghost',
            small: true,
            iconPath: ROTATE_CCW,
            iconSize: 14,
            onTap: () => {
              this.resetOptions();
            },
          })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
    .constraintSize({ maxWidth: 576 })
    .alignItems(HorizontalAlign.Start)
  }

  /* ---------- reading the survey ---------- */

  private measureSpeed(): boolean {
    const doc = AppStore.doc;
    return doc !== null ? doc.measureSpeed : false;
  }

  private serverAddress(): string {
    const doc = AppStore.doc;
    return doc !== null ? doc.iperfServerAdrs : '';
  }

  private testDuration(): number {
    const doc = AppStore.doc;
    return doc !== null ? doc.testDuration : 5;
  }

  private udpTests(): boolean {
    const doc = AppStore.doc;
    return doc !== null ? doc.udpTests : false;
  }

  private currentCommands(): IperfCommands {
    const doc = AppStore.doc;
    if (doc === null) {
      return defaultIperfCommands();
    }
    return doc.iperfCommands;
  }

  private argsFor(test: string): string[] {
    const commands: IperfCommands = this.currentCommands();
    switch (test) {
      case 'tcpDownload':
        return commands.tcpDownload;
      case 'tcpUpload':
        return commands.tcpUpload;
      case 'udpDownload':
        return commands.udpDownload;
      default:
        return commands.udpUpload;
    }
  }

  /* ---------- the address ---------- */

  private addressParses(): boolean {
    return parseServerAddress(this.serverAddress()) !== null;
  }

  private serverHint(): string {
    const address: string = this.serverAddress();
    if (address === '') {
      return 'Enter the address of the computer that runs iperf3 -s.';
    }
    const parsed: ServerAddress | null = parseServerAddress(address);
    if (parsed === null) {
      return "This doesn't look like an address. Use a host name or IP address, optionally followed by :port.";
    }
    if (isLocalAddress(parsed)) {
      return 'This is this computer: the test would not go over Wi-Fi. Use another computer on your network.';
    }
    return '';
  }

  /** A result only shows for the address it was made for. */
  private hasCheck(): boolean {
    return this.checkedAddress !== '' && this.checkedAddress === this.serverAddress();
  }

  /* ---------- the checklist ---------- */

  private iperf3State(): string {
    return AppStore.status.iperf3Version !== null ? 'ok' : 'bad';
  }

  private iperf3Detail(): string {
    const version: string | null = AppStore.status.iperf3Version;
    if (version === null) {
      // There is no iperf3 binary to install here: without the built-in
      // client the speed tests are skipped, and no install hint applies.
      return 'Not found, so speed tests are skipped.';
    }
    if (AppStore.status.mockMode) {
      return 'Mock mode makes up the speed results.';
    }
    return version;
  }

  private serverState(): string {
    if (!this.hasCheck()) {
      return 'unknown';
    }
    return this.checkedReachable ? 'ok' : 'bad';
  }

  private serverDetail(): string {
    if (!this.hasCheck()) {
      return 'Click Test connection to check.';
    }
    if (this.checkedReachable) {
      return `${this.serverAddress()} accepted the connection.`;
    }
    return this.checkedReason;
  }

  /* ---------- writing settings ---------- */

  private setMeasureSpeed(speed: boolean): void {
    const patch: SettingsPatch = { measureSpeed: speed };
    AppStore.patchSettings(patch);
  }

  private setServer(value: string): void {
    const patch: SettingsPatch = { iperfServerAdrs: value.trim() };
    AppStore.patchSettings(patch);
  }

  private setUdpTests(on: boolean): void {
    const patch: SettingsPatch = { udpTests: on };
    AppStore.patchSettings(patch);
  }

  /** The saved duration is a whole number of seconds (1 to 60). */
  private setDuration(value: number): void {
    const rounded: number = Math.round(value);
    if (rounded === this.testDuration()) {
      return;
    }
    const patch: SettingsPatch = { testDuration: rounded };
    AppStore.patchSettings(patch);
  }

  private setOptions(test: string, args: string[]): void {
    const current: IperfCommands = this.currentCommands();
    const next: IperfCommands = {
      tcpDownload: copyArgs(current.tcpDownload),
      tcpUpload: copyArgs(current.tcpUpload),
      udpDownload: copyArgs(current.udpDownload),
      udpUpload: copyArgs(current.udpUpload),
    };
    if (test === 'tcpDownload') {
      next.tcpDownload = copyArgs(args);
    } else if (test === 'tcpUpload') {
      next.tcpUpload = copyArgs(args);
    } else if (test === 'udpDownload') {
      next.udpDownload = copyArgs(args);
    } else {
      next.udpUpload = copyArgs(args);
    }
    const patch: SettingsPatch = { iperfCommands: next };
    AppStore.patchSettings(patch);
  }

  private resetOptions(): void {
    const reset: IperfCommands = defaultIperfCommands();
    const patch: SettingsPatch = { iperfCommands: reset };
    AppStore.patchSettings(patch);
  }

  /**
   * Check the server: a TCP connect, so iperf3 itself does not have to run
   * here. The connection is closed at once and its answer is only shown for
   * the address it was made for.
   */
  private testConnection(): void {
    const address: string = this.serverAddress();
    const parsed: ServerAddress | null = parseServerAddress(address);
    if (parsed === null || this.checking) {
      return;
    }
    const port: number = parsed.port !== null ? parsed.port : DEFAULT_IPERF_PORT;
    this.checking = true;
    canConnect(parsed.host, port).then((reached: boolean) => {
      this.checkedAddress = address;
      this.checkedReachable = reached;
      this.checkedReason = reached ? '' : unreachableReason(address);
      this.checking = false;
    });
  }

}

/** One of the two "What to measure" cards: a radio and its explanation. */
@Component
struct ModeOption {
  @Prop checked: boolean = false;
  @Prop title: string = '';
  @Prop body: string = '';
  onSelect: () => void = () => {};

  build() {
    Row({ space: 12 }) {
      Stack() {
        Circle()
          .width(16)
          .height(16)
          .fill(this.checked ? palette().brand : '#00000000')
          .stroke(this.checked ? palette().brand : palette().input)
          .strokeWidth(1)
        if (this.checked) {
          Circle()
            .width(6)
            .height(6)
            .fill('#FFFFFF')
        }
      }
      .width(16)
      .height(16)
      .margin({ top: 2 })

      Column({ space: 2 }) {
        Text(this.title)
          .fontSize(TEXT_SM)
          .fontWeight(FontWeight.Medium)
          .fontColor(palette().foreground)
        Text(this.body)
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding(12)
    .alignItems(VerticalAlign.Top)
    // The web app tints the checked card with bg-brand-soft/60, a 60%
    // wash over the surface rather than a solid fill.
    .backgroundColor(this.checked ? withAlpha(palette().brandSoft, 0.6) : palette().surface)
    .borderRadius(RADIUS_MD)
    .borderWidth(1)
    .borderColor(this.checked ? palette().brand : palette().border)
    .onClick(() => {
      this.onSelect();
    })
  }
}

/** One line of the "Speed setup" checklist. */
@Component
struct ChecklistItem {
  @Prop state: string = 'unknown';
  @Prop title: string = '';
  @Prop detail: string = '';

  build() {
    Row({ space: 10 }) {
      Column() {
        if (this.state === 'ok') {
          AppIcon({ path: CHECK, iconSize: 16, color: palette().success })
        } else if (this.state === 'bad') {
          AppIcon({ path: X, iconSize: 16, color: palette().destructive })
        } else if (this.state === 'advice') {
          AppIcon({ path: CABLE, iconSize: 16, color: palette().mutedForeground })
        } else {
          AppIcon({ path: CIRCLE_HELP, iconSize: 16, color: palette().mutedForeground })
        }
      }
      .width(16)
      .height(16)
      .margin({ top: 2 })

      Column({ space: 2 }) {
        Text(this.title)
          .fontSize(TEXT_SM)
          .fontWeight(FontWeight.Medium)
          .fontColor(palette().foreground)
        Text(this.detail)
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }
}

/**
 * The extra options of one test, typed as text. What is typed stays as
 * typed; it is saved whenever it reads as valid options.
 */
@Component
struct IperfOptionsField {
  @Prop test: string = '';
  @Prop label: string = '';
  @Prop help: string = '';
  @Prop @Watch('onSavedChanged') value: string[] = [];
  onChange: (args: string[]) => void = () => {};

  @State private draft: string = '';
  @State private error: string = '';
  private savedSignature: string = '';

  aboutToAppear(): void {
    this.draft = formatArgs(this.value);
    this.savedSignature = argsSignature(this.value);
  }

  build() {
    Column({ space: 6 }) {
      FormRow({
        label: this.label,
        help: this.help,
      }) {
        this.optionField()
      }
      if (this.error !== '') {
        Text(`${this.error} Not saved.`)
          .fontSize(TEXT_XS)
          .fontColor(palette().destructive)
      } else if (this.draft.trim() === '') {
        Text() {
          Span(`Runs: ${fixedPart(this.test)} `)
            .fontColor(palette().mutedForeground)
          Span('-J')
            .fontColor(palette().mutedForeground)
        }
        .fontSize(TEXT_XS)
        .fontFamily(MONO_FONT)
        .fontColor(palette().mutedForeground)
        .width('100%')
      } else {
        Text() {
          Span(`Runs: ${fixedPart(this.test)} `)
            .fontColor(palette().mutedForeground)
          Span(`${this.draft.trim()} `)
            .fontColor(palette().foreground)
          Span('-J')
            .fontColor(palette().mutedForeground)
        }
        .fontSize(TEXT_XS)
        .fontFamily(MONO_FONT)
        .fontColor(palette().mutedForeground)
        .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  optionField() {
    TextInput({ text: this.draft, placeholder: 'No extra options' })
      .height(36)
      .width('100%')
      .fontSize(TEXT_XS)
      .fontFamily(MONO_FONT)
      .fontColor(palette().foreground)
      .placeholderColor(palette().mutedForeground)
      .backgroundColor(palette().surface)
      .borderRadius(RADIUS_MD)
      .borderWidth(1)
      .borderColor(this.error !== '' ? palette().destructive : palette().input)
      .padding({ left: 12, right: 12 })
      .onChange((text: string) => {
        this.change(text);
      })
  }

  private change(text: string): void {
    this.draft = text;
    const args: string[] | null = splitArgs(text);
    if (args === null) {
      this.error = 'A quote is not closed.';
      return;
    }
    const problem: string = iperfArgsProblem(args);
    if (problem !== '') {
      this.error = `This ${problem}.`;
      return;
    }
    this.error = '';
    if (argsSignature(args) !== argsSignature(this.value)) {
      this.onChange(args);
    }
  }

  /** The saved options changed elsewhere (a reset): show them. */
  private onSavedChanged(propName: string): void {
    const next: string = argsSignature(this.value);
    if (next === this.savedSignature) {
      return;
    }
    this.savedSignature = next;
    const parsed: string[] | null = splitArgs(this.draft);
    if (parsed === null || argsSignature(parsed) !== next) {
      this.draft = formatArgs(this.value);
      this.error = '';
    }
  }
}
