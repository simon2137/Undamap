/**
 * ColorPicker.ets - the colour input the web app gets for free from
 * `<input type="color">`, and the picker the browser opens for it.
 *
 * The web uses that element in two places (GradientEditor's stop colour and
 * ReadingLabelSettings' text colour), both styled `h-9 w-12 cursor-pointer
 * rounded-md border bg-surface p-1`: a 48x36 field with 4px of padding around
 * the swatch, which opens the platform picker. ArkUI has no colour input, so
 * the field and the picker are both drawn here.
 *
 * The panel copies the browser's own picker, because that is what the
 * screenshots of the web app show: a saturation/value square, then a row with
 * the eyedropper, the current colour and the hue strip, then three channel
 * fields (R, G, B) with the format menu that turns them into a hex field.
 * Sizes below are measured off the upstream screenshot at 1:1 CSS pixels.
 */
import { palette, TEXT_XS, AppIcon, NumberSpinner } from './Ui';
import { RADIUS_SM } from '../common/Theme';
import { CHEVRONS_UP_DOWN, PIPETTE } from '../common/Icons';

/** The field: 48x36 with a 4px pad, the web's `h-9 w-12 p-1`. */
const FIELD_W: number = 48;
const FIELD_H: number = 36;
const FIELD_PAD: number = 4;

/**
 * The panel: 233 wide, a 233x138 saturation/value square flush with the card's
 * top and sides, then 11 of side padding for the eyedropper row and the
 * channel fields. The browser's picker has no margin around the square.
 */
const PANEL_W: number = 233;
const PANEL_PAD: number = 11;
const SV_H: number = 138;
const HUE_H: number = 12;
const DOT: number = 30;
const PIPETTE_W: number = 16;
/** the web's row is `gap`-less with 15 between the eyedropper, dot and strip */
const ROW_GAP: number = 15;

interface Rgb {
  r: number;
  g: number;
  b: number;
}

interface Hsv {
  h: number;
  s: number;
  v: number;
}

/** The channel box's text as a number, falling back to the colour's channel. */
function draftChannel(draft: string, fallback: number): number {
  const parsed: number = Number(draft);
  if (draft.trim() === '' || !Number.isFinite(parsed)) {
    return fallback;
  }
  return parsed;
}

function clamp(value: number, low: number, high: number): number {
  if (!Number.isFinite(value)) {
    return low;
  }
  return Math.min(high, Math.max(low, value));
}

function byteHex(value: number): string {
  const text: string = Math.round(clamp(value, 0, 255)).toString(16).toUpperCase();
  return text.length === 1 ? `0${text}` : text;
}

/** "#RRGGBB" for an "RRGGBB" / "#RRGGBB" / "#RGB", or "" when it isn't one. */
export function normalizeHex(text: string): string {
  const trimmed: string = text.trim();
  const body: string = trimmed.startsWith('#') ? trimmed.substring(1) : trimmed;
  if (/^[0-9a-fA-F]{6}$/.test(body)) {
    return `#${body.toUpperCase()}`;
  }
  if (/^[0-9a-fA-F]{3}$/.test(body)) {
    const r: string = body.charAt(0);
    const g: string = body.charAt(1);
    const b: string = body.charAt(2);
    return `#${r}${r}${g}${g}${b}${b}`.toUpperCase();
  }
  return '';
}

export function hexToRgb(hex: string): Rgb {
  const clean: string = normalizeHex(hex);
  const source: string = clean === '' ? '#000000' : clean;
  const rgb: Rgb = {
    r: parseInt(source.substring(1, 3), 16),
    g: parseInt(source.substring(3, 5), 16),
    b: parseInt(source.substring(5, 7), 16),
  };
  return rgb;
}

export function rgbToHex(rgb: Rgb): string {
  return `#${byteHex(rgb.r)}${byteHex(rgb.g)}${byteHex(rgb.b)}`;
}

function rgbToHsv(rgb: Rgb): Hsv {
  const r: number = clamp(rgb.r, 0, 255) / 255;
  const g: number = clamp(rgb.g, 0, 255) / 255;
  const b: number = clamp(rgb.b, 0, 255) / 255;
  const max: number = Math.max(r, Math.max(g, b));
  const min: number = Math.min(r, Math.min(g, b));
  const span: number = max - min;
  let hue: number = 0;
  if (span !== 0) {
    if (max === r) {
      hue = 60 * (((g - b) / span) % 6);
    } else if (max === g) {
      hue = 60 * (((b - r) / span) + 2);
    } else {
      hue = 60 * (((r - g) / span) + 4);
    }
  }
  if (hue < 0) {
    hue += 360;
  }
  const hsv: Hsv = {
    h: hue,
    s: max === 0 ? 0 : span / max,
    v: max,
  };
  return hsv;
}

function hsvToRgb(hsv: Hsv): Rgb {
  const h: number = ((hsv.h % 360) + 360) % 360;
  const s: number = clamp(hsv.s, 0, 1);
  const v: number = clamp(hsv.v, 0, 1);
  const c: number = v * s;
  const x: number = c * (1 - Math.abs(((h / 60) % 2) - 1));
  const m: number = v - c;
  let r: number = 0;
  let g: number = 0;
  let b: number = 0;
  if (h < 60) {
    r = c;
    g = x;
  } else if (h < 120) {
    r = x;
    g = c;
  } else if (h < 180) {
    g = c;
    b = x;
  } else if (h < 240) {
    g = x;
    b = c;
  } else if (h < 300) {
    r = x;
    b = c;
  } else {
    r = c;
    b = x;
  }
  const rgb: Rgb = {
    r: Math.round((r + m) * 255),
    g: Math.round((g + m) * 255),
    b: Math.round((b + m) * 255),
  };
  return rgb;
}

/** The pure hue at `h`, which the saturation/value square is drawn over. */
function hueColour(hue: number): string {
  return rgbToHex(hsvToRgb({ h: hue, s: 1, v: 1 }));
}

/** One of the picker's three number fields, with its channel letter below. */
@Component
struct ChannelField {
  @Prop label: string = '';
  // The square and the strip move this value, so the field has to follow it;
  // `@Watch` keeps the box in step unless the caret is in it.
  @Prop @Watch('syncDraft') value: number = 0;
  onChange: (value: number) => void = () => {};

  @State private draft: string = '';
  /** The arrows appear on hover or focus, as the browser's spinner does. */
  @State private live: boolean = false;
  private editing: boolean = false;

  aboutToAppear(): void {
    this.draft = String(this.value);
  }

  syncDraft(): void {
    if (!this.editing) {
      this.draft = String(this.value);
    }
  }

  build() {
    Column({ space: 4 }) {
      Stack({ alignContent: Alignment.End }) {
        TextInput({ text: this.draft })
          .type(InputType.Number)
          .height(32)
          .width('100%')
          .fontSize(TEXT_XS)
          .textAlign(TextAlign.Center)
          .fontColor(palette().foreground)
          .backgroundColor(palette().surface)
          .borderRadius(RADIUS_SM)
          .borderWidth(1)
          .borderColor(palette().input)
          .padding({ left: 4, right: 18 })
          .onChange((text: string) => {
            this.draft = text;
            const parsed: number = Number(text);
            if (text.trim() === '' || !Number.isFinite(parsed)) {
              return;
            }
            this.onChange(clamp(parsed, 0, 255));
          })
          .onFocus(() => {
            this.editing = true;
            this.live = true;
          })
          .onBlur(() => {
            this.editing = false;
            this.live = false;
            this.draft = String(this.value);
          })

        NumberSpinner({
          min: 0,
          max: 255,
          step: 1,
          // The box's own text: a typed channel has not been clamped into
          // `value` yet, and stepping from the old one loses the edit.
          value: draftChannel(this.draft, this.value),
          visible: this.live,
          onStep: (value: number) => {
            this.draft = String(value);
            this.onChange(value);
          },
        })
      }
      .width('100%')
      .onHover((isHover: boolean) => {
        this.live = isHover;
      })

      Text(this.label)
        .fontSize(TEXT_XS)
        .fontColor(palette().mutedForeground)
    }
    .layoutWeight(1)
  }
}

/**
 * The picker: saturation/value square, the eyedropper, the current colour and
 * the hue strip, then the channel fields. Emits "#RRGGBB".
 */
@Component
export struct ColorPickerPanel {
  @Prop hex: string = '#000000';
  onPick: (hex: string) => void = () => {};

  @State private hue: number = 0;
  @State private sat: number = 1;
  @State private val: number = 1;
  @State private hexMode: boolean = false;
  @State private hexDraft: string = '';
  @State private squareW: number = 0;
  @State private squareH: number = 0;
  @State private hueW: number = 0;
  /** the colour the last emit came from, so an outside change re-seeds us */
  private seeded: string = '';

  aboutToAppear(): void {
    this.seed();
  }

  /** Re-read the colour when it changed somewhere else (another stop). */
  private seed(): void {
    const clean: string = normalizeHex(this.hex);
    const source: string = clean === '' ? '#000000' : clean;
    if (source === this.seeded) {
      return;
    }
    this.seeded = source;
    const hsv: Hsv = rgbToHsv(hexToRgb(source));
    // A grey has no hue of its own; keep the one the strip already shows so
    // the square doesn't jump back to red whenever a stop turns white.
    if (hsv.s !== 0) {
      this.hue = hsv.h;
    }
    this.sat = hsv.s;
    this.val = hsv.v;
    this.hexDraft = source;
  }

  private current(): string {
    return rgbToHex(hsvToRgb({ h: this.hue, s: this.sat, v: this.val }));
  }

  private emit(): void {
    const next: string = this.current();
    this.seeded = next;
    this.hexDraft = next;
    this.onPick(next);
  }

  private setChannel(channel: string, value: number): void {
    const rgb: Rgb = hsvToRgb({ h: this.hue, s: this.sat, v: this.val });
    const next: Rgb = { r: rgb.r, g: rgb.g, b: rgb.b };
    if (channel === 'r') {
      next.r = value;
    } else if (channel === 'g') {
      next.g = value;
    } else {
      next.b = value;
    }
    const hsv: Hsv = rgbToHsv(next);
    if (hsv.s !== 0) {
      this.hue = hsv.h;
    }
    this.sat = hsv.s;
    this.val = hsv.v;
    this.emit();
  }

  /**
   * Where the hue strip's thumb sits, kept inside the strip. The browser's
   * strip runs red at the left back round to red at the right through magenta
   * and blue, so the hue decreases left to right.
   */
  private hueX(): number {
    if (this.hueW <= 0) {
      return 0;
    }
    const size: number = HUE_H + 8;
    // red sits at both ends of the strip; the browser parks the thumb on the
    // left one for a red, so hue 0 (and 360) counts as the left edge
    const hue: number = ((this.hue % 360) + 360) % 360;
    const fraction: number = hue === 0 ? 0 : (360 - hue) / 360;
    return clamp(fraction * this.hueW - size / 2, -size / 2, this.hueW - size / 2);
  }

  build() {
    // The browser's card has no margin around the square: it runs edge to edge
    // at the top (233x138), and only the rows below it are inset by 11.
    Column() {
      // saturation / value square: the hue, then white across, then black down
      Stack({ alignContent: Alignment.TopStart }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(hueColour(this.hue))
        Column()
          .width('100%')
          .height('100%')
          .linearGradient({
            angle: 90,
            colors: [['#FFFFFFFF', 0], ['#00FFFFFF', 1]],
          })
        Column()
          .width('100%')
          .height('100%')
          .linearGradient({
            angle: 180,
            colors: [['#00000000', 0], ['#FF000000', 1]],
          })
        if (this.squareW > 0) {
          Circle()
            .width(11)
            .height(11)
            .fill('#00000000')
            .stroke('#FFFFFF')
            .strokeWidth(2)
            .position({
              x: clamp(this.sat * this.squareW - 5.5, 0, this.squareW - 11),
              y: clamp((1 - this.val) * SV_H - 5.5, 0, SV_H - 11),
            })
        }
      }
      .width('100%')
      .height(SV_H)
      .clip(true)
      .onAreaChange((oldValue: Area, newValue: Area) => {
        this.squareW = Number(newValue.width);
        this.squareH = Number(newValue.height);
      })
      .onTouch((event: TouchEvent) => {
        if (event.touches.length === 0 || this.squareW <= 0) {
          return;
        }
        this.sat = clamp(event.touches[0].x / this.squareW, 0, 1);
        this.val = clamp(1 - event.touches[0].y / this.squareH, 0, 1);
        if (event.type === TouchType.Move || event.type === TouchType.Down
          || event.type === TouchType.Up) {
          this.emit();
        }
      })

      Column({ space: 9 }) {
        Row({ space: ROW_GAP }) {
          // the browser's eyedropper, which samples a colour off the screen
          Stack() {
            AppIcon({ path: PIPETTE, iconSize: 16, color: palette().foreground })
          }
          .width(PIPETTE_W)
          .height(DOT)
          .accessibilityText('Pick a colour from the screen')
          .onClick(() => {
            // ArkUI offers no screen eyedropper, so this re-emits the colour
            // the picker is already on; it stays for the web's layout.
            this.emit();
          })

          // the colour the picker is on, as the browser shows it
          Column()
            .width(DOT)
            .height(DOT)
            .borderRadius(DOT / 2)
            .backgroundColor(this.current())

          // the hue strip
          Stack({ alignContent: Alignment.TopStart }) {
            Column()
              .width('100%')
              .height(HUE_H)
              .linearGradient({
                angle: 90,
                // the browser's strip: red, magenta, blue, cyan, green, yellow,
                // red - the hue runs down from 360 to 0, not up
                colors: [
                  ['#FFFF0000', 0],
                  ['#FFFF00FF', 1 / 6],
                  ['#FF0000FF', 2 / 6],
                  ['#FF00FFFF', 3 / 6],
                  ['#FF00FF00', 4 / 6],
                  ['#FFFFFF00', 5 / 6],
                  ['#FFFF0000', 1],
                ],
              })
            // the browser's ring thumb: white stroke with the strip showing
            // through the middle. The browser's drop shadow is what keeps the
            // ring visible where it overhangs the white card, so a hairline
            // grey circle behind it stands in for that - `shadow()` renders as
            // an opaque box here.
            Stack() {
              Circle()
                .width(HUE_H + 8)
                .height(HUE_H + 8)
                .fill('#00000000')
                .stroke('#33000000')
                .strokeWidth(1)
              Circle()
                .width(HUE_H + 4)
                .height(HUE_H + 4)
                .fill('#00000000')
                .stroke('#FFFFFF')
                .strokeWidth(2)
            }
            .width(HUE_H + 8)
            .height(HUE_H + 8)
            .position({ x: this.hueX(), y: -4 })
          }
          .layoutWeight(1)
          .height(HUE_H + 8)
          .onAreaChange((oldValue: Area, newValue: Area) => {
            this.hueW = Number(newValue.width);
          })
          .onTouch((event: TouchEvent) => {
            if (event.touches.length === 0 || this.hueW <= 0) {
              return;
            }
            // the strip runs red at the left round to red at the right, so the
            // hue falls left to right and a red parks the thumb on the left
            this.hue = ((1 - clamp(event.touches[0].x / this.hueW, 0, 1)) * 360) % 360;
            if (event.type === TouchType.Move || event.type === TouchType.Down
              || event.type === TouchType.Up) {
              this.emit();
            }
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.hexMode) {
          Row({ space: 6 }) {
            TextInput({ text: this.hexDraft })
              .layoutWeight(1)
              .height(32)
              .fontSize(TEXT_XS)
              .fontFamily('monospace')
              .fontColor(palette().foreground)
              .backgroundColor(palette().surface)
              .borderRadius(RADIUS_SM)
              .borderWidth(1)
              .borderColor(palette().input)
              .padding({ left: 8, right: 8 })
              .onChange((text: string) => {
                this.hexDraft = text;
                const clean: string = normalizeHex(text);
                if (clean === '' || clean === this.seeded) {
                  return;
                }
                const hsv: Hsv = rgbToHsv(hexToRgb(clean));
                if (hsv.s !== 0) {
                  this.hue = hsv.h;
                }
                this.sat = hsv.s;
                this.val = hsv.v;
                this.seeded = clean;
                this.onPick(clean);
              })
              .onBlur(() => {
                this.hexDraft = this.seeded;
              })
            Stack() {
              AppIcon({ path: CHEVRONS_UP_DOWN, iconSize: 14, color: palette().mutedForeground })
            }
            .width(16)
            .height(32)
            .accessibilityText('Show RGB fields')
            .onClick(() => {
              this.hexMode = false;
            })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        } else {
          Row({ space: 7 }) {
            ChannelField({
              label: 'R',
              value: hsvToRgb({ h: this.hue, s: this.sat, v: this.val }).r,
              onChange: (value: number) => {
                this.setChannel('r', value);
              },
            })
            ChannelField({
              label: 'G',
              value: hsvToRgb({ h: this.hue, s: this.sat, v: this.val }).g,
              onChange: (value: number) => {
                this.setChannel('g', value);
              },
            })
            ChannelField({
              label: 'B',
              value: hsvToRgb({ h: this.hue, s: this.sat, v: this.val }).b,
              onChange: (value: number) => {
                this.setChannel('b', value);
              },
            })
            // the browser's format menu, which turns the fields into a hex one
            Stack() {
              AppIcon({ path: CHEVRONS_UP_DOWN, iconSize: 14, color: palette().mutedForeground })
            }
            .width(16)
            .height(32)
            .accessibilityText('Show hex field')
            .onClick(() => {
              this.hexMode = true;
              this.hexDraft = this.seeded;
            })
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
        }
      }
      .width('100%')
      .padding({
        left: PANEL_PAD,
        right: PANEL_PAD,
        top: PANEL_PAD,
        bottom: PANEL_PAD,
      })
      .alignItems(HorizontalAlign.Start)
    }
    .width(PANEL_W)
    .backgroundColor(palette().popover)
    .alignItems(HorizontalAlign.Start)
    .clip(true)
    .onAppear(() => {
      this.seed();
    })
  }
}

/**
 * A colour field: the 48x36 swatch the web styles with `h-9 w-12`, opening
 * the picker below it on a tap.
 */
@Component
export struct ColorField {
  @Prop hex: string = '#000000';
  @Prop label: string = '';
  onPick: (hex: string) => void = () => {};

  @State private open: boolean = false;

  build() {
    Stack() {
      Column()
        .width(FIELD_W - FIELD_PAD * 2)
        .height(FIELD_H - FIELD_PAD * 2)
        .borderRadius(2)
        .backgroundColor(this.hex)
        .borderWidth(1)
        .borderColor('#26000000')
    }
    .width(FIELD_W)
    .height(FIELD_H)
    .padding(FIELD_PAD)
    .backgroundColor(palette().surface)
    .borderRadius(6)
    .borderWidth(1)
    .borderColor(palette().input)
    .accessibilityText(this.label)
    .onClick(() => {
      this.open = !this.open;
    })
    .bindPopup(this.open, {
      builder: () => {
        this.panelBuilder();
      },
      placement: Placement.Bottom,
      enableArrow: false,
      radius: 8,
      popupColor: palette().popover,
      // The default COMPONENT_ULTRA_THICK blur washes the popover colour out
      // to a light grey, so dark-theme text ended up white on near-white.
      backgroundBlurStyle: BlurStyle.NONE,
      onStateChange: (event) => {
        if (!event.isVisible) {
          this.open = false;
        }
      },
    })
  }

  @Builder
  panelBuilder() {
    ColorPickerPanel({
      hex: this.hex,
      onPick: (hex: string) => {
        this.onPick(hex);
      },
    })
  }
}
