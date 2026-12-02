/**
 * GradientEditor.ets - edit the colour stops that map signal strength (0..1)
 * to colour. The same gradient colours the survey dots and every heat map.
 *
 * Ported from src/components/GradientEditor.tsx (§1.5 of port-spec/heatmap.md):
 * a preview strip, the 0/50/100 % captions, one row per stop (position,
 * colour, opacity, the "NN% signal, about XX dBm" sentence, remove) and the
 * Add stop / Reset to default buttons.
 *
 * The preview strip is painted as a row of sampled cells, the way a CSS
 * linear-gradient reads: the colour between two stops is interpolated in
 * RGB, and the alpha channel is ignored, exactly as the heat map's lookup
 * table ignores it.
 */
import { defaultGradient } from '../model/Defaults';
import { percentageToRssi } from '../model/Format';
import { RADIUS_MD, RADIUS_SM } from '../common/Theme';
import { PLUS, ROTATE_CCW, X } from '../common/Icons';
import { AppButton, IconButton, NumberSpinner, palette, TEXT_XS, hexToRgba } from '../components/Ui';
import { ColorField } from '../components/ColorPicker';
import { fill, t } from '../common/I18n';

/** How finely the preview strip is sampled. */
const STRIP_SAMPLES: number = 120;

/**
 * The stop row's columns, in vp. The web lays each row out as
 * `grid-cols-[5.5rem_3rem_5rem_1fr_2rem] gap-2` - position, colour, opacity,
 * the sentence, the remove button - so these are 88, 48, 80 and 32 with 8
 * between them.
 */
const COL_POSITION: number = 88;
const COL_COLOUR: number = 48;
const COL_OPACITY: number = 80;
const COL_REMOVE: number = 32;

interface Rgba {
  r: number;
  g: number;
  b: number;
  a: number;
}

/**
 * One colour stop, as the editor shows it.
 *
 * `@Observed` because the rows are keyed by index (§31): a keyed ForEach does
 * not push new `@Prop` values into a child whose key is unchanged, so the row
 * has to observe the stop object itself, which `@ObjectLink` does.
 */
@Observed
class GradientStop {
  position: number;
  /** the saved "rgba(r, g, b, a)" value */
  colour: string;
  opacity: number;
  /** the same colour as "#RRGGBB" */
  hex: string;

  constructor(position: number, colour: string, opacity: number, hex: string) {
    this.position = position;
    this.colour = colour;
    this.opacity = opacity;
    this.hex = hex;
  }
}

function clampByte(value: number): number {
  if (!Number.isFinite(value)) {
    return 0;
  }
  return Math.round(Math.max(0, Math.min(255, value)));
}

function clampAlpha(value: number): number {
  if (!Number.isFinite(value)) {
    return 1;
  }
  return Math.max(0, Math.min(1, value));
}

function byteHex(value: number): string {
  const text: string = clampByte(value).toString(16).toUpperCase();
  return text.length === 1 ? `0${text}` : text;
}

/** "rgba(255, 0, 0, 0.6)", "rgb(...)" or "#ff0000" to its parts. */
function parseColour(css: string): Rgba {
  const text: string = css.trim();
  if (text.startsWith('#')) {
    const hex: string = text.length === 4
      ? `#${text.charAt(1)}${text.charAt(1)}${text.charAt(2)}${text.charAt(2)}${text.charAt(3)}${text.charAt(3)}`
      : text;
    const colour: Rgba = {
      r: parseInt(hex.substring(1, 3), 16),
      g: parseInt(hex.substring(3, 5), 16),
      b: parseInt(hex.substring(5, 7), 16),
      a: 1,
    };
    return colour;
  }
  const open: number = text.indexOf('(');
  const close: number = text.lastIndexOf(')');
  if (open === -1 || close === -1) {
    const plain: Rgba = { r: 0, g: 0, b: 0, a: 1 };
    return plain;
  }
  const parts: string[] = text.substring(open + 1, close).split(',');
  const colour: Rgba = {
    r: clampByte(parts.length > 0 ? Number(parts[0].trim()) : 0),
    g: clampByte(parts.length > 1 ? Number(parts[1].trim()) : 0),
    b: clampByte(parts.length > 2 ? Number(parts[2].trim()) : 0),
    a: parts.length > 3 ? clampAlpha(Number(parts[3].trim())) : 1,
  };
  return colour;
}

function rgbaToHex(colour: Rgba): string {
  return `#${byteHex(colour.r)}${byteHex(colour.g)}${byteHex(colour.b)}`;
}

function blend(left: Rgba, right: Rgba, t: number): string {
  const mixed: Rgba = {
    r: clampByte(left.r + (right.r - left.r) * t),
    g: clampByte(left.g + (right.g - left.g) * t),
    b: clampByte(left.b + (right.b - left.b) * t),
    a: 1,
  };
  return rgbaToHex(mixed);
}

/** The stops of a gradient, sorted by position. */
function sortedStops(gradient: Record<string, string>): GradientStop[] {
  const stops: GradientStop[] = [];
  for (const key of Object.keys(gradient)) {
    const position: number = Number(key);
    if (!Number.isFinite(position)) {
      continue;
    }
    const colour: string = gradient[key];
    const rgba: Rgba = parseColour(colour);
    stops.push(new GradientStop(position, colour, rgba.a, rgbaToHex(rgba)));
  }
  stops.sort((a: GradientStop, b: GradientStop): number => a.position - b.position);
  return stops;
}

/** The colour of the gradient at `t` (0..1), alpha ignored. */
function gradientColourAt(stops: GradientStop[], t: number): string {
  if (t <= stops[0].position) {
    return stops[0].hex;
  }
  const last: GradientStop = stops[stops.length - 1];
  if (t >= last.position) {
    return last.hex;
  }
  for (let i = 0; i < stops.length - 1; i++) {
    const left: GradientStop = stops[i];
    const right: GradientStop = stops[i + 1];
    if (t >= left.position && t <= right.position) {
      const span: number = right.position - left.position;
      const ratio: number = span === 0 ? 0 : (t - left.position) / span;
      return blend(parseColour(left.colour), parseColour(right.colour), ratio);
    }
  }
  return last.hex;
}

/** The box's text as a number, falling back to the model when it is empty. */
function draftNumber(draft: string, fallback: number): number {
  const parsed: number = Number(draft);
  if (draft.trim() === '' || !Number.isFinite(parsed)) {
    return fallback;
  }
  return parsed;
}

/** A number as the text field shows it: "0.37", "5", "1". */
function formatStop(value: number): string {
  return String(Math.round(value * 1000) / 1000);
}

@Component
export struct GradientEditor {
  @Prop gradient: Record<string, string> = {};
  onChange: (gradient: Record<string, string>) => void = () => {};

  /**
   * The stops as this editor shows them.
   *
   * `gradient` arrives from `AppStore.doc`, a plain static field, so writing it
   * does not re-run the parent's `build()` and the `@Prop` keeps whatever it
   * was given when the dialog opened: the map redrew (that is an imperative
   * canvas call) while the stop swatches stayed on the old colours. Keeping the
   * rows in `@State` here makes every edit show up at once.
   */
  @State private stops: GradientStop[] = [];

  aboutToAppear(): void {
    this.stops = sortedStops(this.gradient);
  }

  build() {
    Column({ space: 12 }) {
      // the preview strip: one cell per sample, the whole width
      Row() {
        ForEach(this.stripColours(), (colour: string, index: number) => {
          Column()
            .layoutWeight(1)
            .height(20)
            .backgroundColor(colour)
        }, (colour: string, index: number) => `${index}`)
      }
      .width('100%')
      .height(20)
      .borderRadius(RADIUS_MD)
      .borderWidth(1)
      .borderColor(palette().border)
      .clip(true)

      Row() {
        Text(t('0% (-100 dBm)'))
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
        Text(t('50% (-70 dBm)'))
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
        Text(t('100% (-40 dBm)'))
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceBetween)

      // the web's `grid-cols-[5.5rem_3rem_5rem_1fr_2rem] gap-2`: 88, 48, 80,
      // the sentence, 32 for the remove button
      Row({ space: 8 }) {
        Text(t('Position'))
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
          .width(COL_POSITION)
        Text(t('Colour'))
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
          .width(COL_COLOUR)
        Text(t('Opacity'))
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
          .width(COL_OPACITY)
      }
      .width('100%')

      Column({ space: 8 }) {
        ForEach(this.stops, (stop: GradientStop, index: number) => {
          GradientStopRow({
            stop: stop,
            canRemove: this.stops.length > 2,
            onPosition: (value: number) => {
              this.replaceStop(stop.position, value, stop.colour);
            },
            onColour: (hex: string) => {
              this.replaceStop(stop.position, stop.position, hexToRgba(hex, stop.opacity));
            },
            onOpacity: (value: number) => {
              this.replaceStop(stop.position, stop.position, hexToRgba(stop.hex, value));
            },
            onRemove: () => {
              this.removeStop(stop.position);
            },
          })
        }, (stop: GradientStop, index: number) => `${index}`)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      Row({ space: 8 }) {
        AppButton({
          label: t('Add stop'),
          variant: 'outline',
          small: true,
          iconPath: PLUS,
          iconSize: 14,
          hint: t('Insert another colour stop in the middle of the widest gap, then set where it sits and what colour it takes.'),
          onTap: () => {
            this.addStop();
          },
        })
        AppButton({
          label: t('Reset to default'),
          variant: 'ghost',
          small: true,
          iconPath: ROTATE_CCW,
          iconSize: 14,
          onTap: () => {
            this.resetToDefault();
          },
        })
      }
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  /** One colour per sample of the preview strip. */
  private stripColours(): string[] {
    const stops: GradientStop[] = this.stops;
    const out: string[] = [];
    if (stops.length === 0) {
      return out;
    }
    for (let i = 0; i < STRIP_SAMPLES; i++) {
      out.push(gradientColourAt(stops, i / (STRIP_SAMPLES - 1)));
    }
    return out;
  }

  /**
   * Move a stop (deleting its old key) or change its colour. `from` is the
   * position it had, `to` the position it gets.
   */
  private replaceStop(from: number, to: number, colour: string): void {
    const next: Record<string, string> = {};
    for (const stop of this.stops) {
      if (stop.position !== from) {
        next[String(stop.position)] = stop.colour;
      }
    }
    next[String(to)] = colour;
    this.commit(next);
  }

  private removeStop(position: number): void {
    if (this.stops.length <= 2) {
      return;
    }
    const next: Record<string, string> = {};
    for (const stop of this.stops) {
      if (stop.position !== position) {
        next[String(stop.position)] = stop.colour;
      }
    }
    this.commit(next);
  }

  /** Halfway into the widest gap, rounded to two decimals. */
  private addStop(): void {
    const stops: GradientStop[] = this.stops;
    let bestGap: number = 0;
    let at: number = 0.5;
    for (let i = 0; i < stops.length - 1; i++) {
      const gap: number = stops[i + 1].position - stops[i].position;
      if (gap > bestGap) {
        bestGap = gap;
        at = Math.round(((stops[i].position + stops[i + 1].position) / 2) * 100) / 100;
      }
    }
    const next: Record<string, string> = {};
    for (const stop of stops) {
      next[String(stop.position)] = stop.colour;
    }
    next[String(at)] = 'rgba(128, 128, 128, 0.6)';
    this.commit(next);
  }

  private resetToDefault(): void {
    this.commit(defaultGradient());
  }

  /**
   * Re-read our own rows from a new gradient, then tell the page.
   *
   * The rows are keyed by index (§31) and each one holds an `@ObjectLink` to a
   * `GradientStop`, so the objects have to survive the update: replacing the
   * array with fresh ones would leave every row observing an orphan. The stops
   * are therefore reused by index and their fields written in place.
   */
  private commit(gradient: Record<string, string>): void {
    const next: GradientStop[] = sortedStops(gradient);
    const merged: GradientStop[] = [];
    for (let i = 0; i < next.length; i++) {
      const existing: GradientStop | undefined = this.stops[i];
      if (existing === undefined) {
        merged.push(next[i]);
      } else {
        existing.position = next[i].position;
        existing.colour = next[i].colour;
        existing.opacity = next[i].opacity;
        existing.hex = next[i].hex;
        merged.push(existing);
      }
    }
    this.stops = merged;
    this.onChange(gradient);
  }
}

/**
 * One stop: its position, colour, opacity, the "NN% signal, about XX dBm"
 * sentence and the remove button, on one row the way the web's
 * `grid-cols-[5.5rem_3rem_5rem_1fr_2rem]` lays them out.
 */
@Component
struct GradientStopRow {
  /**
   * The stop this row edits. `@ObjectLink` rather than four `@Prop`s because the
   * parent keys these rows by index (§31): a keyed ForEach does not re-push
   * props into a child whose key did not change, so a `@Prop` would keep the
   * colour it had when the row first appeared and the swatch would stay stale.
   * Observing the object itself sidesteps that.
   */
  @ObjectLink @Watch('syncDrafts') stop: GradientStop;
  @Prop canRemove: boolean = true;

  onPosition: (value: number) => void = () => {};
  onColour: (hex: string) => void = () => {};
  onOpacity: (value: number) => void = () => {};
  onRemove: () => void = () => {};

  @State private positionDraft: string = '';
  @State private opacityDraft: string = '';
  /** which box the caret is in, so a re-seed does not rewrite it mid-edit */
  private editingPosition: boolean = false;
  private editingOpacity: boolean = false;
  /** the arrows show while the row's box is hovered or focused */
  @State private livePosition: boolean = false;
  @State private liveOpacity: boolean = false;

  aboutToAppear(): void {
    this.syncDrafts();
  }

  private syncDrafts(): void {
    if (!this.editingPosition) {
      this.positionDraft = formatStop(this.stop.position);
    }
    if (!this.editingOpacity) {
      this.opacityDraft = formatStop(this.stop.opacity);
    }
  }

  build() {
    Row({ space: 8 }) {
      Stack({ alignContent: Alignment.End }) {
        TextInput({ text: this.positionDraft })
          .type(InputType.NUMBER_DECIMAL)
          .height(36)
          .width('100%')
          .fontSize(TEXT_XS)
          .fontColor(palette().foreground)
          .backgroundColor(palette().surface)
          .borderRadius(RADIUS_SM)
          .borderWidth(1)
          .borderColor(palette().input)
          .padding({ left: 8, right: 20 })
          .onChange((value: string) => {
            this.positionDraft = value;
            const parsed: number = parseFloat(value);
            if (!Number.isFinite(parsed) || parsed < 0 || parsed > 1) {
              return;
            }
            if (Math.abs(parsed - this.stop.position) < 0.0001) {
              return;
            }
            this.onPosition(parsed);
          })
          .onFocus(() => {
            this.editingPosition = true;
            this.livePosition = true;
          })
          .onBlur(() => {
            this.editingPosition = false;
            this.livePosition = false;
            this.positionDraft = formatStop(this.stop.position);
          })

        NumberSpinner({
          min: 0,
          max: 1,
          step: 0.05,
          // Step from what the box shows: a hand-typed value has not reached
          // the stop yet, and stepping from the stale one jumps backwards.
          value: draftNumber(this.positionDraft, this.stop.position),
          visible: this.livePosition,
          onStep: (value: number) => {
            this.positionDraft = formatStop(value);
            this.onPosition(value);
          },
        })
          .margin({ right: 1 })
      }
      .width(COL_POSITION)
      .onHover((isHover: boolean) => {
        this.livePosition = isHover;
      })

      // The web puts `<input type="color">` here - the swatch that opens the
      // picker - not a swatch plus a hex text field.
      ColorField({
        hex: this.stop.hex,
        label: t('Stop colour'),
        onPick: (hex: string) => {
          this.onColour(hex);
        },
      })
        .width(COL_COLOUR)

      Stack({ alignContent: Alignment.End }) {
        TextInput({ text: this.opacityDraft })
          .type(InputType.NUMBER_DECIMAL)
          .height(36)
          .width('100%')
          .fontSize(TEXT_XS)
          .fontColor(palette().foreground)
          .backgroundColor(palette().surface)
          .borderRadius(RADIUS_SM)
          .borderWidth(1)
          .borderColor(palette().input)
          .padding({ left: 8, right: 20 })
          .onChange((value: string) => {
            this.opacityDraft = value;
            const parsed: number = parseFloat(value);
            if (!Number.isFinite(parsed) || parsed < 0 || parsed > 1) {
              return;
            }
            if (Math.abs(parsed - this.stop.opacity) < 0.0001) {
              return;
            }
            this.onOpacity(parsed);
          })
          .onFocus(() => {
            this.editingOpacity = true;
            this.liveOpacity = true;
          })
          .onBlur(() => {
            this.editingOpacity = false;
            this.liveOpacity = false;
            this.opacityDraft = formatStop(this.stop.opacity);
          })

        NumberSpinner({
          min: 0,
          max: 1,
          step: 0.1,
          value: draftNumber(this.opacityDraft, this.stop.opacity),
          visible: this.liveOpacity,
          onStep: (value: number) => {
            this.opacityDraft = formatStop(value);
            this.onOpacity(value);
          },
        })
          .margin({ right: 1 })
      }
      .width(COL_OPACITY)
      .onHover((isHover: boolean) => {
        this.liveOpacity = isHover;
      })

      Text(fill(t('{percent}% signal, about {dbm} dBm'), {
        'percent': String(Math.round(this.stop.position * 100)),
        'dbm': String(percentageToRssi(this.stop.position * 100)),
      }))
        .fontSize(TEXT_XS)
        .fontColor(palette().mutedForeground)
        .layoutWeight(1)

      IconButton({
        path: X,
        buttonSize: COL_REMOVE,
        iconSize: 16,
        color: palette().mutedForeground,
        disabled: !this.canRemove,
        onTap: () => {
          this.onRemove();
        },
      })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }
}
