/**
 * HeatmapsTab.ets - the Heat maps tab: which maps to show, the colour scale
 * of each, the radius, the reading labels, and the gallery of rendered
 * maps. Ported from src/components/Heatmaps.tsx.
 *
 * Each tile is an ArkUI Canvas at the floor plan's pixel size, scaled down
 * to the tile width - so the map is composed exactly as the web app's canvas
 * is, and the downloaded PNG keeps that resolution.
 */
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { componentSnapshot } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { AppStore } from '../store/AppStore';
import { HeatmapScale, SurveyDocument, SurveyPoint } from '../model/Types';
import {
  HeatmapRange,
  displayUnit,
  influenceRadius,
  savedScale,
} from '../model/HeatmapModel';
import { HeatmapGeometry, HeatmapRender, HeatmapSpec, MapRender } from '../heatmap/HeatmapRender';
import {
  AppButton,
  AppIcon,
  AppSwitch,
  CheckboxRow,
  FormRow,
  HelpDot,
  HOVER_TIPS,
  IconButton,
  ModalFrame,
  NumberField,
  SectionTitle,
  SliderRow,
  TEXT_BASE,
  TEXT_LG,
  TEXT_SM,
  TEXT_XS,
  palette,
} from '../components/Ui';
import { RADIUS_MD, withAlpha } from '../common/Theme';
import { GradientEditor } from '../components/GradientEditor';
import { ColorField } from '../components/ColorPicker';
import { saveBinaryFile } from '../common/Files';
import { apNameFor, formatZoom } from '../model/Format';
import {
  SCAN_SPLITS,
  ScanMapSpec,
  ScannedNetwork,
  hasScans,
  networkName,
  ownNetwork,
  scanMapSpecs,
  scannedNetworks,
} from '../model/NearbyNetworks';
import { CHEVRON_DOWN, DOWNLOAD, FLASK_CONICAL, MAXIMIZE, MAXIMIZE_2, X, ZOOM_IN, ZOOM_OUT } from '../common/Icons';
import { fill, pointsCount, t } from '../common/I18n';

/** The zoom range and the button steps, the same numbers as lib/zoom-pan.ts. */
const MIN_ZOOM: number = 1;
const MAX_ZOOM: number = 8;
const ZOOM_STEPS: number[] = [1, 1.5, 2, 3, 4, 6, 8];


const METRIC_ORDER: string[] = [
  'signalStrength', 'snr', 'tcpDownload', 'tcpUpload', 'udpDownload', 'udpUpload',
];

const PROPERTY_ORDER: string[] = [
  'bitsPerSecond', 'jitterMs', 'lostPackets', 'retransmits', 'packetsReceived',
];

export function metricTitle(metric: string): string {
  switch (metric) {
    case 'signalStrength':
      return t('Signal strength');
    case 'snr':
      return t('Signal-to-noise ratio');
    case 'tcpDownload':
      return t('Download speed');
    case 'tcpUpload':
      return t('Upload speed');
    case 'udpDownload':
      return t('Fixed-rate download (UDP)');
    default:
      return t('Fixed-rate upload (UDP)');
  }
}

export function propertyTitle(property: string): string {
  switch (property) {
    case 'bitsPerSecond':
      return t('Speed (Mbps)');
    case 'jitterMs':
      return t('Jitter, delay variation (ms)');
    case 'lostPackets':
      return t('Lost packets');
    case 'retransmits':
      return t('Resent data (retransmits)');
    case 'packetsReceived':
      return t('Packets received');
    default:
      return t('Signal');
  }
}

function propertyNote(property: string): string {
  switch (property) {
    case 'jitterMs':
    case 'lostPackets':
    case 'packetsReceived':
      return t('fixed rate');
    case 'retransmits':
      return 'download';
    default:
      return '';
  }
}

function singleMapProperty(metric: string): string {
  if (metric === 'signalStrength' || metric === 'snr') {
    return metric;
  }
  return '';
}

function availableProperties(metric: string): string[] {
  switch (metric) {
    case 'tcpDownload':
      return ['bitsPerSecond', 'retransmits'];
    case 'tcpUpload':
      return ['bitsPerSecond'];
    case 'udpDownload':
    case 'udpUpload':
      return ['bitsPerSecond', 'jitterMs', 'lostPackets', 'packetsReceived'];
    default:
      return [];
  }
}

export function speedMapTitle(metric: string, property: string): string {
  if (property === 'bitsPerSecond') {
    return `${metricTitle(metric)} (Mbps)`;
  }
  return `${metricTitle(metric)}: ${propertyTitle(property).toLowerCase()}`;
}

function scaleTitle(property: string): string {
  if (property === 'signalStrength') {
    return t('Signal strength (%)');
  }
  if (property === 'snr') {
    return t('Signal-to-noise ratio (dB)');
  }
  return propertyTitle(property);
}

@Component
struct ScaleControl {
  @Prop spec: HeatmapSpec = { key: '', metric: '', property: '', title: '' };
  @Prop saved: HeatmapScale | undefined = undefined;
  @Prop automatic: HeatmapRange = { min: 0, max: 100 };
  onChange: (scale: HeatmapScale) => void = () => {};

  @State private minDraft: string = '';
  @State private maxDraft: string = '';
  @State private fixed: boolean = false;
  private seeded: string = '';

  aboutToAppear(): void {
    this.seed();
  }

  private seed(): void {
    const saved: HeatmapScale | undefined = this.saved;
    let enabled: boolean = false;
    let current: HeatmapRange = this.automatic;
    if (saved !== undefined && saved !== null) {
      enabled = saved.enabled;
      current = { min: saved.min, max: saved.max };
    }
    const key: string = `${current.min}:${current.max}:${enabled}`;
    if (key !== this.seeded) {
      this.seeded = key;
      this.minDraft = String(current.min);
      this.maxDraft = String(current.max);
      this.fixed = enabled;
    }
  }

  build() {
    Column({ space: 8 }) {
      Row() {
        Text(scaleTitle(this.spec.property))
          .fontSize(TEXT_SM)
          .fontColor(palette().foreground)
          .layoutWeight(1)
        AppButton({
          label: this.fixed ? t('Fixed') : t('Auto'),
          small: true,
          variant: this.fixed ? 'default' : 'outline',
          onTap: () => {
            const next: boolean = !this.fixed;
            this.fixed = next;
            this.onChange({
              min: this.automatic.min,
              max: this.automatic.max,
              enabled: next,
            });
            this.seed();
          },
        })
      }
      .width('100%')

      if (this.fixed) {
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text(t('Min'))
              .fontSize(TEXT_XS)
              .fontColor(palette().mutedForeground)
            NumberField({
              value: Number(this.minDraft),
              min: 0,
              max: 1000000,
              onCommit: (value: number) => {
                this.minDraft = String(value);
                this.commit();
              },
            })
          }
          .layoutWeight(1)
          Column({ space: 2 }) {
            Text(t('Max'))
              .fontSize(TEXT_XS)
              .fontColor(palette().mutedForeground)
            NumberField({
              value: Number(this.maxDraft),
              min: 0,
              max: 1000000,
              onCommit: (value: number) => {
                this.maxDraft = String(value);
                this.commit();
              },
            })
          }
          .layoutWeight(1)
          Text(displayUnit(this.spec.property))
            .fontSize(TEXT_XS)
            .fontColor(palette().mutedForeground)
            .margin({ top: 14 })
        }
        .width('100%')
      }
    }
    .width('100%')
  }

  private commit(): void {
    const min: number = Number(this.minDraft);
    const max: number = Number(this.maxDraft);
    if (Number.isFinite(min) && Number.isFinite(max) && min >= 0 && max > min) {
      this.onChange({ min: min, max: max, enabled: true });
    }
  }
}

@Component
struct EmptyTile {
  @Prop title: string = '';
  @Prop body: string = '';

  build() {
    Column() {
      Text(this.title)
        .fontSize(TEXT_SM)
        .fontWeight(FontWeight.Medium)
        .fontColor(palette().foreground)
      Text(this.body)
        .fontSize(TEXT_SM)
        .fontColor(palette().mutedForeground)
        .margin({ top: 4 })
    }
    .alignItems(HorizontalAlign.Start)
    .justifyContent(FlexAlign.End)
    .padding(16)
    .width('100%')
    .aspectRatio(4 / 3)
    .borderRadius(8)
    .borderWidth(1)
    .borderStyle(BorderStyle.Dashed)
    .borderColor(palette().border)
  }
}

/** One map tile: a Canvas at the plan's pixel size, scaled to the tile. */
@Component
struct HeatmapTileView {
  // Same reason as `asPercentage`: a re-rendered map arrives as a new `item`,
  // and the canvas has to be told to draw it.
  @Prop @Watch('onChanged') item: MapRender = {
    spec: { key: '', metric: '', property: '', title: '' },
    title: '',
    basePath: '',
    png: null,
    geometry: { w: 0, h: 0, fontPx: 0, legendBar: 0, legendWidth: 0, captionH: 0, margin: 0, outW: 0, outH: 0 },
    data: [],
    range: null,
    count: 0,
    error: '',
  };
  /**
   * Percent or dBm for the signal legend.
   *
   * `@Watch` is what makes the switch work: `@Prop` alone re-runs `build()`,
   * but a Canvas keeps the pixels it already has - `onReady` fires once - so
   * the legend and the reading labels stayed in the old unit until something
   * else happened to redraw them.
   */
  @Prop @Watch('onChanged') asPercentage: boolean = true;
  @Prop showControls: boolean = true;
  onEnlarge: () => void = () => {};
  @StorageLink('rev') @Watch('onChanged') rev: number = 0;
  @State private canvasW: number = 0;
  @State private canvasH: number = 0;

  private ctx: CanvasRenderingContext2D =
    new CanvasRenderingContext2D(new RenderingContextSettings(true));

  onChanged(): void {
    this.redraw();
  }

  private redraw(): void {
    const doc: SurveyDocument | null = AppStore.doc;
    if (doc === null || this.item.geometry.outW <= 0 || this.canvasW <= 0) {
      return;
    }
    HeatmapRender.drawAll(this.ctx, doc, this.item, this.asPercentage, this.canvasW, this.canvasH);
  }

  /**
   * How far the tile's control buttons stop from the right edge, in vp.
   *
   * The tile's top-right corner belongs to the legend: its bar and its
   * percentages are drawn into the image's last column. The web can hide its
   * buttons there until hover; a touch screen shows them all the time, so
   * they stop just left of that column instead of landing on the "100%".
   */
  private controlsInset(): number {
    const geometry: HeatmapGeometry = this.item.geometry;
    if (this.canvasW <= 0 || geometry.outW <= 0) {
      return 0;
    }
    const scale: number = this.canvasW / geometry.outW;
    const legend: number = (geometry.legendWidth + geometry.margin) * scale;
    // two 28vp buttons, their gap and the row's own padding, plus a margin
    return legend + 8;
  }

  /** The composed map as a PNG, saved where the user chooses. */
  private async savePng(): Promise<void> {
    try {
      // the composed tile: plan, heat, labels, legend and caption
      const snapshot: image.PixelMap = await componentSnapshot.get('heatmap-' + this.item.spec.key);
      const packer = image.createImagePacker();
      const data: ArrayBuffer = await packer.packing(snapshot, { format: 'image/png', quality: 100 });
      packer.release();
      snapshot.release();
      const context = getContext(this) as common.UIAbilityContext;
      const name: string = this.item.title.replace(/[^\w]+/g, '_') + '.png';
      await saveBinaryFile(context, name, new Uint8Array(data), 'image/png');
    } catch (e) {
      AppStore.toast(fill(t('Could not save the image: {error}'),
        { 'error': e instanceof Error ? e.message : String(e) }));
    }
  }

  /**
   * vp per floor-plan pixel: the tile's width over the composed image's width.
   *
   * The canvas and the base image have to agree on this, or the plan and its
   * legend drift apart. `drawAll` already uses the same number.
   */
  private planScale(): number {
    const geometry: HeatmapGeometry = this.item.geometry;
    if (this.canvasW <= 0 || geometry.outW <= 0) {
      return 0;
    }
    return this.canvasW / geometry.outW;
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.item.basePath !== '') {
        // The raster is the floor plan plus its heat layer only - the legend
        // and the caption are drawn on top by the canvas. It therefore has to
        // sit exactly where the canvas draws the plan (`margin` in, at plan
        // size), not stretched over the whole tile: filling the tile pushed
        // the plan underneath the legend, so the colour bar overlapped the
        // rooms instead of standing beside them as it does on the web
        // (Heatmaps.tsx draws the legend at `margin + W + margin`).
        Image('file://' + this.item.basePath)
          .position({
            x: this.item.geometry.margin * this.planScale(),
            y: this.item.geometry.margin * this.planScale(),
          })
          .width(this.item.geometry.w * this.planScale())
          .height(this.item.geometry.h * this.planScale())
          .objectFit(ImageFit.Fill)
          .interpolation(ImageInterpolation.High)
      }
      Canvas(this.ctx)
        .width('100%')
        .height('100%')
        .onReady(() => {
          this.redraw();
        })

      if (this.showControls) {
        Row({ space: 4 }) {
          // upstream HeatmapImage: `rounded-md bg-popover/90 p-1.5` buttons
          // (28) holding `h-4 w-4` icons (16), lifted by `shadow-float` and
          // with no border of their own.
          IconButton({
            path: MAXIMIZE_2,
            buttonSize: 28,
            iconSize: 16,
            bg: palette().popover,
            bordered: false,
            // HeatmapImage.tsx:27 / :36 - the two overlay buttons.
            hint: t('Enlarge'),
            onTap: () => {
              this.onEnlarge();
            },
          })
          IconButton({
            path: DOWNLOAD,
            buttonSize: 28,
            iconSize: 16,
            bg: palette().popover,
            bordered: false,
            hint: t('Download PNG'),
            onTap: () => {
              this.savePng();
            },
          })
        }
        .padding(8)
        // the web puts these at the tile's top-right corner
        // (HeatmapImage.tsx:19 `absolute right-2 top-2`); they stay visible
        // here because a touch screen has no hover to reveal them (D4).
        // The corner itself belongs to the legend now that its type is drawn
        // at the right size, so they stop at the legend's left edge instead
        // of covering the "100%" label.
        .position({ top: 0, right: this.controlsInset() })
      }
    }
    .width('100%')
    .aspectRatio(this.item.geometry.outW > 0 && this.item.geometry.outH > 0
      ? this.item.geometry.outW / this.item.geometry.outH : 4 / 3)
    .clip(true)
    .borderRadius(8)
    .borderWidth(1)
    .borderColor(palette().border)
    .backgroundColor('#FFFFFF')
    .id('heatmap-' + this.item.spec.key)
    .onAreaChange((oldValue: Area, newValue: Area) => {
      const width: number = Number(newValue.width);
      const height: number = Number(newValue.height);
      if (width > 0 && height > 0) {
        this.canvasW = width;
        this.canvasH = height;
        this.redraw();
      }
    })
  }
}

/**
 * The enlarged map: upstream's HeatmapModal + ZoomPanViewport.
 *
 * The dialog is `max-h-[92vh] w-[min(96vw,1400px)] p-4 sm:p-6` (HeatmapModal
 * :26), its header is one row with the title on the left and an outline
 * "Download PNG" button on the right, and the picture sits in a frame that is
 * `rounded-md bg-white` with the zoom controls in its top-right corner. The
 * frame shows the image *fitted* to the space left over after the header and
 * the dialog's padding (useZoomPan's `maxHeight: h * 0.92 - 110`), and zoom is
 * relative to that fit - 100% means "fits", not "one image pixel per vp".
 */
@Component
struct EnlargedHeatmap {
  @Prop @Watch('onChanged') item: MapRender = {
    spec: { key: '', metric: '', property: '', title: '' },
    title: '',
    basePath: '',
    png: null,
    geometry: { w: 0, h: 0, fontPx: 0, legendBar: 0, legendWidth: 0, captionH: 0, margin: 0, outW: 0, outH: 0 },
    data: [],
    range: null,
    count: 0,
    error: '',
  };
  @Prop @Watch('onChanged') asPercentage: boolean = true;
  @StorageLink('rev') @Watch('onChanged') rev: number = 0;
  /** the window, which is what upstream's `96vw` / `92vh` are measured against */
  @StorageLink('windowWidth') @Watch('onChanged') windowWidth: number = 1440;
  @StorageLink('windowHeight') @Watch('onChanged') windowHeight: number = 800;

  /** the fitted frame, in vp: the image's aspect at the space it is given */
  @State private frameW: number = 0;
  @State private frameH: number = 0;
  @State private zoom: number = 1;
  @State private cx: number = 0;
  @State private cy: number = 0;

  private ctx: CanvasRenderingContext2D =
    new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private lastPanX: number = 0;
  private lastPanY: number = 0;
  private pinchBase: number = 1;

  onChanged(): void {
    this.fitFrame();
    this.redraw();
  }

  aboutToAppear(): void {
    this.fitFrame();
  }

  private aspect(): number {
    const geometry: HeatmapGeometry = this.item.geometry;
    return geometry.outW > 0 && geometry.outH > 0 ? geometry.outW / geometry.outH : 4 / 3;
  }

  /** The largest frame of the image's aspect that fits the room available. */
  private fitFrame(): void {
    // Upstream sizes the viewport against the *window*, not against whatever
    // the layout happened to hand down: `w-[min(96vw,1400px)]` for the dialog
    // and `maxHeight: h * 0.92 - 110` for the picture (useZoomPan). Measuring
    // the content box instead made the frame as tall as its own aspect asked
    // for, so a wide map pushed the dialog past its 92vh and got clipped.
    const pad: number = this.windowWidth >= 640 ? 24 : 16;
    const availW: number = Math.min(this.windowWidth * 0.96, 1400) - pad * 2;
    const availH: number = Math.max(200, this.windowHeight * 0.92 - 110);
    if (availW <= 0 || availH <= 0) {
      return;
    }
    const aspect: number = this.aspect();
    let w: number = availW;
    let h: number = w / aspect;
    if (h > availH) {
      h = availH;
      w = h * aspect;
    }
    this.frameW = Math.max(1, Math.round(w));
    this.frameH = Math.max(1, Math.round(h));
    if (this.zoom <= 1) {
      this.cx = this.item.geometry.outW / 2;
      this.cy = this.item.geometry.outH / 2;
    }
  }

  private clampZoom(zoom: number): number {
    if (!Number.isFinite(zoom)) {
      return MIN_ZOOM;
    }
    return Math.min(MAX_ZOOM, Math.max(MIN_ZOOM, zoom));
  }

  private clampView(zoom: number, cx: number, cy: number): number[] {
    const z: number = this.clampZoom(zoom);
    const hw: number = this.item.geometry.outW / (2 * z);
    const hh: number = this.item.geometry.outH / (2 * z);
    const x: number = Number.isFinite(cx)
      ? Math.min(this.item.geometry.outW - hw, Math.max(hw, cx)) : this.item.geometry.outW / 2;
    const y: number = Number.isFinite(cy)
      ? Math.min(this.item.geometry.outH - hh, Math.max(hh, cy)) : this.item.geometry.outH / 2;
    return [z, x, y];
  }

  private stepZoom(direction: number): void {
    let target: number = this.zoom;
    if (direction > 0) {
      for (const step of ZOOM_STEPS) {
        if (step > this.zoom + 1e-6) {
          target = step;
          break;
        }
      }
    } else {
      for (let i = ZOOM_STEPS.length - 1; i >= 0; i--) {
        if (ZOOM_STEPS[i] < this.zoom - 1e-6) {
          target = ZOOM_STEPS[i];
          break;
        }
      }
    }
    const view: number[] = this.clampView(target, this.cx, this.cy);
    this.zoom = view[0];
    this.cx = view[1];
    this.cy = view[2];
    this.redraw();
  }

  private resetView(): void {
    this.zoom = MIN_ZOOM;
    this.cx = this.item.geometry.outW / 2;
    this.cy = this.item.geometry.outH / 2;
    this.redraw();
  }

  /**
   * The same picture the tile draws, at zoom and pan.
   *
   * `drawAll` composes plan + heat + labels + legend + caption in the image's
   * own pixels, so the enlarged view is that image transformed, not a second
   * renderer: one code path, one appearance.
   */
  private redraw(): void {
    const doc: SurveyDocument | null = AppStore.doc;
    const geometry: HeatmapGeometry = this.item.geometry;
    if (doc === null || geometry.outW <= 0 || this.frameW <= 0 || this.frameH <= 0) {
      return;
    }
    const ctx = this.ctx;
    ctx.clearRect(0, 0, this.frameW, this.frameH);
    const scale: number = this.viewScale();
    ctx.save();
    // Only the pan is applied here. The zoom is handed to `drawAll` as a
    // larger display size, so that it scales the canvas itself - `ctx.scale`
    // never touches `ctx.font`, and doing the zoom out here would leave the
    // reading labels and the legend type at 100% while the picture grew.
    ctx.translate(this.frameW / 2 - this.cx * scale, this.frameH / 2 - this.cy * scale);
    HeatmapRender.drawAll(ctx, doc, this.item, this.asPercentage,
      geometry.outW * scale, geometry.outH * scale, false);
    ctx.restore();
  }

  /** vp per composed-image pixel at the current zoom. */
  private viewScale(): number {
    const geometry: HeatmapGeometry = this.item.geometry;
    if (geometry.outW <= 0) {
      return 0;
    }
    return (this.frameW / geometry.outW) * this.zoom;
  }

  /** Where the plan+heat raster sits inside the frame, in vp. */
  private rasterLeft(): number {
    const scale: number = this.viewScale();
    return this.frameW / 2 - this.cx * scale + this.item.geometry.margin * scale;
  }

  private rasterTop(): number {
    const scale: number = this.viewScale();
    return this.frameH / 2 - this.cy * scale + this.item.geometry.margin * scale;
  }

  build() {
    Column({ space: 16 }) {
      // DialogHeader: `flex-row items-center justify-between gap-4 pr-8`
      Row({ space: 16 }) {
        Text(this.item.title)
          .fontSize(TEXT_BASE)
          .fontWeight(FontWeight.Medium)
          .fontColor(palette().foreground)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        AppButton({
          label: t('Download PNG'),
          variant: 'outline',
          small: true,
          iconPath: DOWNLOAD,
          iconSize: 14,
          gap: 8,
          onTap: () => {
            this.savePng();
          },
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      // `pr-8` leaves the dialog's own close button its corner
      .padding({ right: 32 })

      Stack({ alignContent: Alignment.TopStart }) {
        // The plan + heat layer is a raster file, not something the canvas
        // draws (see HeatmapTileView: the canvas paints only the layers above
        // it). Without this Image the enlarged view had the legend, the
        // captions and the readings floating on white. It is placed with the
        // same transform the canvas uses, so the two stay locked together.
        if (this.item.basePath !== '') {
          Image('file://' + this.item.basePath)
            .position({ x: this.rasterLeft(), y: this.rasterTop() })
            .width(this.item.geometry.w * this.viewScale())
            .height(this.item.geometry.h * this.viewScale())
            .objectFit(ImageFit.Fill)
            .interpolation(ImageInterpolation.High)
            .draggable(false)
        }
        Canvas(this.ctx)
          .width(this.frameW)
          .height(this.frameH)
          .onReady(() => {
            this.redraw();
          })
          .gesture(
            GestureGroup(GestureMode.Exclusive,
              PanGesture({ fingers: 1 })
                .onActionStart(() => {
                  this.lastPanX = 0;
                  this.lastPanY = 0;
                })
                .onActionUpdate((event: GestureEvent) => {
                  if (this.zoom <= MIN_ZOOM) {
                    return;
                  }
                  const scale: number = (this.frameW / this.item.geometry.outW) * this.zoom;
                  const view: number[] = this.clampView(this.zoom,
                    this.cx - (event.offsetX - this.lastPanX) / scale,
                    this.cy - (event.offsetY - this.lastPanY) / scale);
                  this.cx = view[1];
                  this.cy = view[2];
                  this.lastPanX = event.offsetX;
                  this.lastPanY = event.offsetY;
                  this.redraw();
                }),
              PinchGesture({ fingers: 2 })
                .onActionStart(() => {
                  this.pinchBase = this.zoom;
                })
                .onActionUpdate((event: GestureEvent) => {
                  // `event.scale` is relative to the start of the pinch, not to
                  // the previous frame, so it multiplies the zoom the gesture
                  // began at.
                  const view: number[] = this.clampView(this.pinchBase * event.scale, this.cx, this.cy);
                  this.zoom = view[0];
                  this.cx = view[1];
                  this.cy = view[2];
                  this.redraw();
                }),
            ),
          )

        // ZoomControls: `absolute right-2 top-2 rounded-md border bg-popover/95
        // p-0.5 shadow-float`, h-7 w-7 buttons with h-4 w-4 icons and no border
        // of their own.
        Row({ space: 2 }) {
          IconButton({
            path: ZOOM_OUT,
            buttonSize: 28,
            iconSize: 16,
            bg: '#00000000',
            disabled: this.zoom <= MIN_ZOOM,
            // ZoomPanViewport.tsx:84 / :103 / :114.
            hint: t('Zoom out (-)'),
            onTap: () => {
              this.stepZoom(-1);
            },
          })
          Text(formatZoom(this.zoom))
            .fontSize(TEXT_XS)
            .fontColor(palette().mutedForeground)
            .width(44)
            .textAlign(TextAlign.Center)
          IconButton({
            path: ZOOM_IN,
            buttonSize: 28,
            iconSize: 16,
            bg: '#00000000',
            disabled: this.zoom >= MAX_ZOOM,
            hint: t('Zoom in (+)'),
            onTap: () => {
              this.stepZoom(1);
            },
          })
          IconButton({
            path: MAXIMIZE,
            buttonSize: 28,
            iconSize: 16,
            bg: '#00000000',
            disabled: this.zoom <= MIN_ZOOM,
            hint: t('Fit to view (0)'),
            onTap: () => {
              this.resetView();
            },
          })
        }
        .padding(2)
        .borderRadius(RADIUS_MD)
        .backgroundColor(withAlpha(palette().popover, 0.95))
        .borderWidth(1)
        .borderColor(palette().border)
        .position({ x: this.frameW - 138, y: 8 })
        .opacity(this.frameW > 170 ? 1 : 0)
      }
      .width(this.frameW)
      .height(this.frameH)
      // ZoomPanViewport: `rounded-md bg-white` — the frame, not the canvas,
      // carries the white and the clip, so the raster image inside is clipped
      // by the same corner.
      .backgroundColor('#FFFFFF')
      .borderRadius(RADIUS_MD)
      .clip(true)
    }
    .width('100%')
    // ZoomPanViewport centres the frame in the dialog (`relative mx-auto`):
    // the dialog is 96vw wide whatever the image's aspect, so a narrow map
    // would otherwise sit hard against the left edge with a band of empty
    // dialog beside it.
    .alignItems(HorizontalAlign.Center)
  }

  /** The composed map as a PNG, saved where the user chooses. */
  private async savePng(): Promise<void> {
    try {
      // Upstream's modal downloads the map's own PNG (`downloadImage(src,
      // ...)`) - the full-resolution composed image, not a screenshot of the
      // frame it happens to be shown in. `item.png` is exactly those bytes.
      const bytes: Uint8Array | null = this.item.png;
      if (bytes === null) {
        AppStore.toast(t('Could not save the image: {error}')
          .replace('{error}', t('the map has not finished rendering')));
        return;
      }
      const context = getContext(this) as common.UIAbilityContext;
      const name: string = this.item.title.replace(/[^\w]+/g, '_') + '.png';
      await saveBinaryFile(context, name, bytes, 'image/png');
    } catch (e) {
      AppStore.toast(fill(t('Could not save the image: {error}'),
        { 'error': e instanceof Error ? e.message : String(e) }));
    }
  }
}

@Component
export struct HeatmapsTab {
  /** 0 light, 1 dark: a changed value re-renders the palette */
  @Prop theme: number = 0;

  @State private selectedMetrics: string[] = ['signalStrength'];
  @State private selectedProperties: string[] = ['bitsPerSecond'];
  @State private asPercentage: boolean = true;
  @State private rendered: MapRender[] = [];
  @State private rendering: boolean = false;
  @State private scalesOpen: boolean = false;
  @State private showLook: boolean = false;
  /**
   * The label colour the picker last gave us.
   *
   * The swatch and the sliders read `AppStore.doc`, which is a plain static
   * field: writing it does not re-run `build()`, so the swatch kept showing
   * the colour the document had when the block first appeared. Holding the
   * pick here gives the field something ArkUI actually watches.
   */
  @State private textColour: string = '';
  @State private enlargedKey: string = '';
  /** Scanned signal: off until ticked; the survey's own network to start with */
  @State private showScanned: boolean = false;
  @State private pickedNetwork: string = '';
  /** "" is a hidden network's real name, so a pick needs its own flag */
  @State private networkPicked: boolean = false;
  @State private scanSplit: string = 'best';
  /**
   * The window width in vp. The upstream grid's breakpoints are Tailwind's
   * `md:` (768px) and `2xl:` (1536px), which media queries resolve against the
   * viewport, not against the element's own box — so this must be the window,
   * not the gallery container.
   */
  @StorageLink('windowWidth') windowWidth: number = 1440;
  @StorageLink('rev') @Watch('onStoreChanged') rev: number = 0;
  /**
   * The three slider values, mirrored as `@State`.
   *
   * `AppStore.doc` is a plain static field, so writing it does not re-run
   * `build()`: the thumb moved (the Slider animates itself) but the read-out
   * beside the label kept the value the block had when it first appeared, and
   * the "Back to automatic" link never came or went. A copy ArkUI can see is
   * the only way the read-out follows the drag.
   */
  @State private textScale: number = -1;
  @State private bgOpacity: number = -1;
  @State private radiusPx: number = -1;
  /**
   * Whether the radius is still the automatic one.
   *
   * The "Back to automatic" link is shown from this, not from the document:
   * a `@Builder` that reads `AppStore.doc` is not re-evaluated when the store
   * changes, so the link stayed on screen after it had been clicked.
   */
  @State private radiusAuto: boolean = true;
  /** the "Show readings at points" switch, mirrored for the same reason */
  @State private showLabels: boolean = false;
  /** true between the first `Moving` and the `End` of a slider drag */
  private dragging: boolean = false;

  private renderSeq: number = 0;
  private scheduleTimer: number = -1;
  private renderedDocStamp: string = '';

  aboutToAppear(): void {
    this.seedTextColour();
    this.seedSliderValues();
    this.scheduleRender();
  }

  onStoreChanged(): void {
    this.seedTextColour();
    this.seedSliderValues();
    this.scheduleRender();
  }

  /**
   * Take the saved slider values, unless a drag is in flight — the drag owns
   * them until it ends, and a revision landing mid-drag (the settings debounce
   * writes one) would otherwise snap the thumb back under the finger.
   */
  private seedSliderValues(): void {
    const doc: SurveyDocument | null = AppStore.doc;
    if (doc === null || this.dragging) {
      return;
    }
    this.textScale = doc.pointValueScale;
    this.bgOpacity = doc.pointValueOpacity;
    this.radiusPx = doc.radiusDivider !== null ? doc.radiusDivider : influenceRadius(doc).radius;
    this.radiusAuto = doc.radiusDivider === null;
    this.showLabels = doc.showPointValues;
  }

  /** Take the saved label colour, unless the picker is mid-drag on a new one. */
  private seedTextColour(): void {
    const doc: SurveyDocument | null = AppStore.doc;
    if (doc === null) {
      return;
    }
    if (this.textColour === '') {
      this.textColour = doc.pointValueColor;
    }
  }

  private doc(): SurveyDocument | null {
    return AppStore.doc;
  }

  private pointsSignature(): string {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null) {
      return '';
    }
    const parts: string[] = [];
    parts.push(String(doc.surveyPoints.length));
    parts.push(String(doc.dimensions.width));
    parts.push(String(doc.dimensions.height));
    parts.push(doc.floorplanImageName);
    parts.push(JSON.stringify(doc.gradient));
    parts.push(String(doc.radiusDivider));
    parts.push(String(doc.minOpacity));
    parts.push(String(doc.maxOpacity));
    parts.push(String(doc.showPointValues));
    parts.push(String(doc.pointValueScale));
    parts.push(String(doc.pointValueOpacity));
    parts.push(doc.pointValueColor);
    parts.push(JSON.stringify(doc.accessPoints));
    parts.push(JSON.stringify(doc.heatmapRanges));
    parts.push(this.asPercentage ? '1' : '0');
    parts.push(this.selectedMetrics.join(','));
    parts.push(this.selectedProperties.join(','));
    parts.push(this.showScanned
      ? `scan:${this.scanSplit}:${this.networkPicked ? this.pickedNetwork : '-'}`
      : '');
    for (const p of doc.surveyPoints) {
      parts.push(`${p.id}:${p.isEnabled ? 1 : 0}:${p.x}:${p.y}:${p.wifiData.signalStrength}`);
    }
    return parts.join('|');
  }

  /**
   * Queue a render.
   *
   * Idle, this is a debounce: a burst of setting changes renders once. During
   * a drag it is a throttle instead - a debounce that every finger movement
   * resets never fires until the drag ends, which is precisely the "the map
   * does not move while I drag" complaint.
   */
  private scheduleRender(): void {
    if (this.scheduleTimer !== -1) {
      if (this.dragging) {
        return;
      }
      clearTimeout(this.scheduleTimer);
    }
    const delay: number = this.dragging ? 90 : 40;
    this.scheduleTimer = setTimeout((): void => {
      this.scheduleTimer = -1;
      this.renderNow();
    }, delay);
  }

  /** The survey's points, or none before a survey loads. */
  private points(): SurveyPoint[] {
    const doc: SurveyDocument | null = this.doc();
    return doc === null ? [] : doc.surveyPoints;
  }

  /** Does any point have a scan? Then "Scanned signal" is offered. */
  private anyScans(): boolean {
    return hasScans(this.points());
  }

  private networks(): ScannedNetwork[] {
    return scannedNetworks(this.points());
  }

  /** The network shown: the one picked, else the survey's own. */
  private scanNetwork(): ScannedNetwork | undefined {
    const networks: ScannedNetwork[] = this.networks();
    if (this.networkPicked) {
      for (const n of networks) {
        if (n.ssid === this.pickedNetwork) {
          return n;
        }
      }
    }
    const own: string | undefined = ownNetwork(this.points(), networks);
    for (const n of networks) {
      if (n.ssid === own) {
        return n;
      }
    }
    return undefined;
  }

  private scanMapTitle(split: string): string {
    if (split === 'band') {
      return t('Per band');
    }
    if (split === 'accessPoint') {
      return t('Per access point');
    }
    return t('Best signal');
  }

  private wantedMaps(): HeatmapSpec[] {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null) {
      return [];
    }
    const out: HeatmapSpec[] = [];
    for (const metric of this.selectedMetrics) {
      const single: string = singleMapProperty(metric);
      if (single !== '') {
        if (single === 'snr' && !this.hasNoise()) {
          continue;
        }
        out.push({ key: single, metric: metric, property: single, title: metricTitle(metric) });
        continue;
      }
      if (!this.hasSpeed()) {
        continue;
      }
      for (const property of this.selectedProperties) {
        if (availableProperties(metric).indexOf(property) === -1) {
          continue;
        }
        out.push({
          key: `${metric}-${property}`,
          metric: metric,
          property: property,
          title: speedMapTitle(metric, property),
        });
      }
    }
    if (this.showScanned) {
      const doc: SurveyDocument | null = this.doc();
      const specs: ScanMapSpec[] = scanMapSpecs(
        this.scanNetwork(),
        this.scanSplit,
        (bssid: string): string | undefined =>
          apNameFor(bssid, doc === null ? undefined : doc.apMapping),
      );
      for (const spec of specs) {
        out.push({
          key: `scan-${spec.id}`,
          metric: 'signalStrength',
          property: 'signalStrength',
          title: spec.label,
          include: spec.include,
          scanned: true,
        });
      }
    }
    return out;
  }

  private async renderNow(): Promise<void> {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null) {
      return;
    }
    // While a slider is under the finger the map is rendered at half
    // resolution: a quarter of the pixels, so the picture keeps up with the
    // drag instead of arriving after it. The release renders it in full.
    const quality: number = this.dragging ? 0.35 : 1;
    // The quality is part of the stamp, or the release would be skipped as
    // "already rendered" and the map would stay soft.
    const signature: string = `${quality}|${this.pointsSignature()}`;
    if (signature === this.renderedDocStamp && this.rendered.length > 0) {
      return;
    }
    const seq: number = this.renderSeq + 1;
    this.renderSeq = seq;
    this.rendering = true;
    const wanted: HeatmapSpec[] = this.wantedMaps();
    const results: MapRender[] = [];
    for (const spec of wanted) {
      const prepared: MapRender = await HeatmapRender.prepare(doc, spec, this.asPercentage, quality);
      if (seq !== this.renderSeq) {
        return;
      }
      results.push(prepared);
    }
    if (seq !== this.renderSeq) {
      return;
    }
    this.rendered = results;
    this.renderedDocStamp = signature;
    this.rendering = false;
  }

  private toggleMetric(metric: string): void {
    const next: string[] = [];
    const has: boolean = this.selectedMetrics.indexOf(metric) !== -1;
    for (const m of METRIC_ORDER) {
      if (m === metric) {
        if (!has) {
          next.push(m);
        }
      } else if (this.selectedMetrics.indexOf(m) !== -1) {
        next.push(m);
      }
    }
    this.selectedMetrics = next;
    this.scheduleRender();
  }

  private toggleProperty(property: string): void {
    const next: string[] = [];
    const has: boolean = this.selectedProperties.indexOf(property) !== -1;
    for (const p of PROPERTY_ORDER) {
      if (p === property) {
        if (!has) {
          next.push(p);
        }
      } else if (this.selectedProperties.indexOf(p) !== -1) {
        next.push(p);
      }
    }
    this.selectedProperties = next;
    this.scheduleRender();
  }

  private updateScale(key: string, scale: HeatmapScale): void {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null) {
      return;
    }
    const ranges: Record<string, HeatmapScale> = {};
    for (const k of Object.keys(doc.heatmapRanges)) {
      ranges[k] = doc.heatmapRanges[k];
    }
    ranges[key] = scale;
    AppStore.patchSettings({ heatmapRanges: ranges });
    AppStore.flushSettings();
  }

  private hasNoise(): boolean {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null) {
      return false;
    }
    return doc.surveyPoints.some((p): boolean => {
      return p.wifiData.noise !== undefined && p.wifiData.noise !== null &&
        p.wifiData.noise < 0 && p.wifiData.rssi !== 0;
    });
  }

  private hasSpeed(): boolean {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null) {
      return false;
    }
    return doc.surveyPoints.some((p): boolean => {
      return p.iperfData.tcpDownload !== null || p.iperfData.tcpUpload !== null ||
        p.iperfData.udpDownload !== null || p.iperfData.udpUpload !== null;
    });
  }

  private pointCount(): number {
    const doc: SurveyDocument | null = this.doc();
    return doc === null ? 0 : doc.surveyPoints.length;
  }

  private pointsUsedText(): string {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null) {
      return '';
    }
    const total: number = doc.surveyPoints.length;
    let enabled: number = 0;
    for (const p of doc.surveyPoints) {
      if (p.isEnabled) {
        enabled++;
      }
    }
    const unit: string = total === 1 ? t('point') : t('points');
    return fill(t('{enabled} of {total} {unit} used{rendering}'), {
      'enabled': String(enabled),
      'total': String(total),
      'unit': unit,
      'rendering': this.rendering ? t(', rendering') : '',
    });
  }

  private anyIperfSelected(): boolean {
    for (const metric of this.selectedMetrics) {
      if (singleMapProperty(metric) === '') {
        return true;
      }
    }
    return false;
  }

  private mapsOfMetric(metric: string): HeatmapSpec[] {
    const out: HeatmapSpec[] = [];
    const single: string = singleMapProperty(metric);
    if (single !== '') {
      if (single === 'snr' && !this.hasNoise()) {
        return out;
      }
      out.push({ key: single, metric: metric, property: single, title: metricTitle(metric) });
      return out;
    }
    if (!this.hasSpeed()) {
      return out;
    }
    for (const property of this.selectedProperties) {
      if (availableProperties(metric).indexOf(property) !== -1) {
        out.push({
          key: `${metric}-${property}`,
          metric: metric,
          property: property,
          title: speedMapTitle(metric, property),
        });
      }
    }
    return out;
  }

  private automaticRange(spec: HeatmapSpec): HeatmapRange {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null) {
      return { min: 0, max: 100 };
    }
    return HeatmapRender.automaticRange(doc, spec);
  }

  private savedScaleOfKey(key: string): HeatmapScale | undefined {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null) {
      return undefined;
    }
    return savedScale(doc, key);
  }

  /** The radius the slider shows: the drag's value, else the saved one. */
  private radiusValue(): number {
    if (this.radiusPx >= 0) {
      return this.radiusPx;
    }
    const doc: SurveyDocument | null = this.doc();
    if (doc === null) {
      return 100;
    }
    const radius = influenceRadius(doc);
    return doc.radiusDivider !== null ? doc.radiusDivider : radius.radius;
  }

  /**
   * "180 px (auto)" while the radius is automatic, "570 px" once the slider
   * has been touched. It reads the mirrored value, not the document, so it
   * follows the thumb instead of lagging a store revision behind.
   */
  private radiusReadout(): string {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null) {
      return '';
    }
    if (this.radiusPx < 0) {
      const radius = influenceRadius(doc);
      return radius.automatic ? `${radius.radius} px (auto)` : `${Math.round(radius.radius)} px`;
    }
    return this.radiusAuto
      ? `${Math.round(this.radiusPx)} px (auto)`
      : `${Math.round(this.radiusPx)} px`;
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Text('')
        .fontSize(0)
        .width(0)
        .height(0)
        .id('rev-' + this.rev)

      Column({ space: 16 }) {
        Column() {
          Text(t('Heat maps'))
            .fontSize(TEXT_LG)
            // The web title is `text-lg font-semibold` (28px line box) and the
            // paragraph `text-sm` (20px), stacked with no gap.
            .lineHeight(28)
            .fontWeight(FontWeight.Medium)
            .fontColor(palette().foreground)
          Text(t('Adjust the radius until the spots grow together, then download the maps you need.'))
            .fontSize(TEXT_SM)
            .lineHeight(20)
            .fontColor(palette().mutedForeground)
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')

        Row({ space: 24 }) {
          // The web sidebar is `space-y-6` (24px between the blocks) and
          // `lg:sticky`: it keeps its full height and the *page* scrolls.
          // It used to be an inner Scroll capped at `maxHeight: '100%'`,
          // which cut the last row in half (the radius readout lost its
          // bottom) and left the slider, the legend switch and the points
          // line unreachable behind a blank band at the bottom-left.
          Column({ space: 24 }) {
            this.showBlock()
            if (this.anyScans() && this.showScanned) {
              this.scannedBlock()
            }
            if (this.anyIperfSelected()) {
              this.propertyBlock()
            }
            this.colourScalesBlock()
            AppButton({
              label: t('Colours and opacity'),
              variant: 'outline',
              small: true,
              iconPath: FLASK_CONICAL,
              onTap: () => {
                this.showLook = true;
              },
            })
            this.labelsBlock()
            this.radiusBlock()
            if (this.selectedMetrics.indexOf('signalStrength') !== -1) {
              // The web row is a `<label>` wrapping the shadcn `Switch`
              // (`h-6 w-11`, gap-2.5), not a checkbox: Heatmaps.tsx:771.
              Row({ space: 10 }) {
                AppSwitch({
                  checked: this.asPercentage,
                  onToggle: (value: boolean) => {
                    this.asPercentage = value;
                    this.scheduleRender();
                  },
                })
                Text(this.asPercentage ? t('Signal legend in percent') : t('Signal legend in dBm'))
                  .fontSize(TEXT_SM)
                  .fontColor(palette().foreground)
                  // the web wraps switch and text in one <label>, so the
                  // words toggle it too
                  .onClick(() => {
                    this.asPercentage = !this.asPercentage;
                    this.scheduleRender();
                  })
              }
              .width('100%')
            }
            Text(this.pointsUsedText())
              .fontSize(TEXT_XS)
              .fontColor(palette().mutedForeground)
          }
          .width(256)
          .alignItems(HorizontalAlign.Start)

          Column({ space: 16 }) {
            this.gallery()
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
        // No `layoutWeight(1)`: the row is the page's content, so it has to
        // take the height of its taller column (the sidebar) and let the page
        // scroll. Weighting it to the leftover space capped it at the
        // viewport and clipped the sidebar's last rows.
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      ModalFrame({
        visible: this.showLook,
        title: t('Heat map colours'),
        description: t('Green is good. The signal scale runs from 0% (no signal, -100 dBm) to 100% (-40 dBm). Speed maps use the same colours across their own range, or a fixed one set under Colour scales.'),
        maxWidth: 576,
        onClose: () => {
          this.showLook = false;
          AppStore.flushSettings();
        },
      }) {
        Column({ space: 16 }) {
          FormRow({ label: t('Colour stops') }) {
            GradientEditor({
              gradient: this.doc() !== null ? (this.doc() as SurveyDocument).gradient : {},
              onChange: (gradient: Record<string, string>) => {
                AppStore.patchSettings({ gradient: gradient });
                this.scheduleRender();
              },
            })
          }
          // the web's `grid gap-4 sm:grid-cols-2`: two equal columns. FormRow is
          // itself `w-full`, so it has to sit in a weighted column of its own -
          // two `w-full` children straight in a Row make the first one take the
          // dialog's whole width and push the second out of the card (§32).
          Row({ space: 16 }) {
            Column() {
              FormRow({
                label: t('Opacity at strongest'),
                help: t('How much the heat map covers the floor plan where the signal is strongest. 0 is invisible, 1 is solid.'),
              }) {
                NumberField({
                  value: this.doc() !== null ? (this.doc() as SurveyDocument).maxOpacity : 0.7,
                  min: 0,
                  max: 1,
                  step: 0.1,
                  onCommit: (value: number) => {
                    AppStore.patchSettings({ maxOpacity: value });
                    this.scheduleRender();
                  },
                })
              }
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Column() {
              FormRow({ label: t('Opacity at weakest'), help: t('Opacity where the signal is weakest.') }) {
                NumberField({
                  value: this.doc() !== null ? (this.doc() as SurveyDocument).minOpacity : 0.2,
                  min: 0,
                  max: 1,
                  step: 0.1,
                  onCommit: (value: number) => {
                    AppStore.patchSettings({ minOpacity: value });
                    this.scheduleRender();
                  },
                })
              }
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
      }
    }
    .width('100%')
    // No `height('100%')`: the tab sits inside the page's Scroll, where 100%
    // is the viewport — that capped the tab at one screen and clipped the
    // sidebar's last rows. It takes its content's height instead, as the web
    // page does.
    .bindContentCover(this.enlargedKey !== '', this.enlargeBuilder(), {
      modalTransition: ModalTransition.DEFAULT,
      onDisappear: () => {
        this.enlargedKey = '';
      },
    })
  }

  @Builder
  private showBlock() {
    // The web stacks the Show list with no gap; the 6px below the heading
    // comes from the heading's own `mb-1.5`, which SectionTitle already
    // carries. A Column space here added 2px between every row.
    Column() {
      SectionTitle({ title: t('Show') })
      CheckboxRow({
        label: t('Signal strength'),
        checked: this.selectedMetrics.indexOf('signalStrength') !== -1,
        onToggle: () => {
          this.toggleMetric('signalStrength');
        },
      })
      CheckboxRow({
        label: t('Signal-to-noise ratio'),
        checked: this.selectedMetrics.indexOf('snr') !== -1,
        disabled: !this.hasNoise(),
        onToggle: () => {
          this.toggleMetric('snr');
        },
      })
      if (!this.hasNoise() && this.pointCount() > 0) {
        Text(t('Signal-to-noise ratio needs noise readings. macOS and some Linux Wi-Fi drivers report them; Windows does not.'))
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
          .margin({ top: 4 })
      }
      if (this.hasSpeed()) {
        Text(t('Speed'))
          .fontSize(TEXT_XS)
          .fontWeight(FontWeight.Medium)
          .fontColor(palette().mutedForeground)
          .margin({ top: 12, bottom: 4 })
        CheckboxRow({
          label: metricTitle('tcpDownload'),
          checked: this.selectedMetrics.indexOf('tcpDownload') !== -1,
          onToggle: () => {
            this.toggleMetric('tcpDownload');
          },
        })
        CheckboxRow({
          label: metricTitle('tcpUpload'),
          checked: this.selectedMetrics.indexOf('tcpUpload') !== -1,
          onToggle: () => {
            this.toggleMetric('tcpUpload');
          },
        })
        CheckboxRow({
          label: metricTitle('udpDownload'),
          checked: this.selectedMetrics.indexOf('udpDownload') !== -1,
          onToggle: () => {
            this.toggleMetric('udpDownload');
          },
        })
        CheckboxRow({
          label: metricTitle('udpUpload'),
          checked: this.selectedMetrics.indexOf('udpUpload') !== -1,
          onToggle: () => {
            this.toggleMetric('udpUpload');
          },
        })
      } else if (this.pointCount() > 0) {
        Text() {
          if (this.doc() !== null && (this.doc() as SurveyDocument).measureSpeed) {
            Span(t('Speed maps appear once a point has a speed reading. None has one yet: check the speed setup in '))
          } else {
            Span(t('This survey measures signal only. To add speed maps, choose Signal and speed in '))
          }
          Span(t('Settings'))
            .fontColor(palette().brand)
          Span('.')
        }
        .fontSize(TEXT_XS)
        .fontColor(palette().mutedForeground)
        .margin({ top: 12 })
        .onClick(() => {
          AppStore.setTab(3);
        })
      }
      if (this.anyScans()) {
        CheckboxRow({
          label: t('Scanned signal'),
          checked: this.showScanned,
          onToggle: () => {
            this.showScanned = !this.showScanned;
            this.scheduleRender();
          },
        })
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }

  @Builder
  private propertyBlock() {
    Column({ space: 2 }) {
      SectionTitle({ title: t('Speed detail') })
      CheckboxRow({
        label: propertyTitle('bitsPerSecond'),
        checked: this.selectedProperties.indexOf('bitsPerSecond') !== -1,
        onToggle: () => {
          this.toggleProperty('bitsPerSecond');
        },
      })
      CheckboxRow({
        label: propertyTitle('jitterMs'),
        note: propertyNote('jitterMs'),
        checked: this.selectedProperties.indexOf('jitterMs') !== -1,
        onToggle: () => {
          this.toggleProperty('jitterMs');
        },
      })
      CheckboxRow({
        label: propertyTitle('lostPackets'),
        note: propertyNote('lostPackets'),
        checked: this.selectedProperties.indexOf('lostPackets') !== -1,
        onToggle: () => {
          this.toggleProperty('lostPackets');
        },
      })
      CheckboxRow({
        label: propertyTitle('retransmits'),
        note: propertyNote('retransmits'),
        checked: this.selectedProperties.indexOf('retransmits') !== -1,
        onToggle: () => {
          this.toggleProperty('retransmits');
        },
      })
      CheckboxRow({
        label: propertyTitle('packetsReceived'),
        note: propertyNote('packetsReceived'),
        checked: this.selectedProperties.indexOf('packetsReceived') !== -1,
        onToggle: () => {
          this.toggleProperty('packetsReceived');
        },
      })
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }

  @Builder
  private colourScalesBlock() {
    Column({ space: 8 }) {
      Row() {
        Text(t('Colour scales'))
          .fontSize(TEXT_SM)
          // The web heading is an h3 with `text-sm`: a 20px line box.
          .lineHeight(20)
          .fontWeight(FontWeight.Medium)
          .fontColor(palette().foreground)
        Blank()
        Row() {
          AppIcon({ path: CHEVRON_DOWN, iconSize: 16, color: palette().mutedForeground })
        }
        .rotate({ angle: this.scalesOpen ? 180 : 0 })
      }
      .width('100%')
      .onClick(() => {
        this.scalesOpen = !this.scalesOpen;
      })

      if (this.scalesOpen) {
        Column({ space: 16 }) {
          if (this.mapsOfMetric('signalStrength').length > 0 && this.selectedMetrics.indexOf('signalStrength') !== -1) {
            this.scaleGroup('signalStrength')
          }
          if (this.selectedMetrics.indexOf('snr') !== -1 && this.mapsOfMetric('snr').length > 0) {
            this.scaleGroup('snr')
          }
          if (this.selectedMetrics.indexOf('tcpDownload') !== -1) {
            this.scaleGroup('tcpDownload')
          }
          if (this.selectedMetrics.indexOf('tcpUpload') !== -1) {
            this.scaleGroup('tcpUpload')
          }
          if (this.selectedMetrics.indexOf('udpDownload') !== -1) {
            this.scaleGroup('udpDownload')
          }
          if (this.selectedMetrics.indexOf('udpUpload') !== -1) {
            this.scaleGroup('udpUpload')
          }
        }
        .width('100%')
        .padding({ top: 8 })
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }

  @Builder
  private scaleGroup(metric: string) {
    if (this.mapsOfMetric(metric).length > 0) {
      Column({ space: 12 }) {
        Text(metricTitle(metric))
          .fontSize(TEXT_XS)
          .fontWeight(FontWeight.Medium)
          .fontColor(palette().mutedForeground)
        ForEach(this.mapsOfMetric(metric), (spec: HeatmapSpec) => {
          ScaleControl({
            spec: spec,
            saved: this.savedScaleOfKey(spec.key),
            automatic: this.automaticRange(spec),
            onChange: (scale: HeatmapScale) => {
              this.updateScale(spec.key, scale);
            },
          })
        }, (spec: HeatmapSpec) => spec.key)
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
    }
  }

  @Builder
  private labelsBlock() {
    // The web block is a plain <div>: the heading's own `mb-1.5` (6px) is the
    // only gap before the switch row, and the paragraph adds `mt-1` (4px). A
    // Column space here inserted another 8px after the heading and pushed
    // everything below it down.
    Column() {
      SectionTitle({ title: t('Labels') })
      Row({ space: 10 }) {
        AppSwitch({
          checked: this.showLabels,
          onToggle: (value: boolean) => {
            this.showLabels = value;
            AppStore.patchSettings({ showPointValues: value });
            AppStore.flushSettings();
            this.scheduleRender();
          },
        })
        Text(t('Show readings at points'))
          .fontSize(TEXT_SM)
          .fontColor(palette().foreground)
      }
      .width('100%')

      Text(t('Put each measurement\'s value on its spot, on the colour of its dot on the floor plan.'))
        .fontSize(TEXT_XS)
        // the web paragraph is `mt-1 text-xs`
        .margin({ top: 4 })
        .fontColor(palette().mutedForeground)

      if (this.showLabels) {
        Column({ space: 12 }) {
          SliderRow({
            label: t('Text size'),
            readout: `${Math.round(this.textScale >= 0 ? this.textScale : 75)}%`,
            value: this.textScale >= 0 ? this.textScale : 75,
            min: 40,
            max: 160,
            step: 5,
            onChange: (value: number, mode: SliderChangeMode) => {
              // The read-out follows the finger, and so does the map: the patch
              // is applied to the document (not just to the mirror) and the
              // render scheduled, so a drag shows the radius growing as it is
              // dragged. The write to disk is what waits for the release.
              this.textScale = Math.round(value);
              this.dragging = true;
              AppStore.patchSettings({ pointValueScale: this.textScale });
              this.scheduleRender();
              if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                this.dragging = false;
                AppStore.flushSettings();
              }
            },
          })
          SliderRow({
            label: t('Background opacity'),
            readout: `${Math.round((this.bgOpacity >= 0 ? this.bgOpacity : 0.5) * 100)}%`,
            value: this.bgOpacity >= 0 ? this.bgOpacity : 0.5,
            min: 0,
            max: 1,
            step: 0.05,
            onChange: (value: number, mode: SliderChangeMode) => {
              this.bgOpacity = Math.round(value * 100) / 100;
              this.dragging = true;
              AppStore.patchSettings({ pointValueOpacity: this.bgOpacity });
              this.scheduleRender();
              if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                this.dragging = false;
                AppStore.flushSettings();
              }
            },
          })
          // The web's row is `<label>` + `<input type="color">` (h-9 w-12),
          // i.e. a swatch that opens the picker and no hex field beside it:
          // ReadingLabelSettings.tsx:88-99.
          Row({ space: 8 }) {
            Text(t('Text colour'))
              .fontSize(TEXT_SM)
              .fontColor(palette().foreground)
              .layoutWeight(1)
            ColorField({
              hex: this.textColour !== ''
                ? this.textColour
                : (this.doc() !== null ? (this.doc() as SurveyDocument).pointValueColor : '#14181f'),
              label: t('Text colour'),
              onPick: (hex: string) => {
                this.textColour = hex;
                AppStore.patchSettings({ pointValueColor: hex });
                AppStore.flushSettings();
                this.scheduleRender();
              },
            })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .padding({ top: 8 })
        .border({ width: { top: 1 }, color: palette().border })
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }

  @Builder
  private scannedBlock() {
    Column({ space: 6 }) {
      SectionTitle({ title: t('Scanned signal') })
      Text(t('What every access point reaches, not only the one this computer was connected to.'))
        .fontSize(TEXT_XS)
        .fontColor(palette().mutedForeground)

      Text(t('Network'))
        .fontSize(TEXT_XS)
        .fontColor(palette().mutedForeground)
        .margin({ top: 4 })
      Select(this.networkOptions())
        .selected(this.selectedNetworkIndex())
        .value(this.selectedNetworkLabel())
        .font({ size: TEXT_SM })
        .fontColor(palette().foreground)
        .selectedOptionFont({ size: TEXT_SM })
        .optionFont({ size: TEXT_SM })
        .backgroundColor(palette().surface)
        .width('100%')
        .height(32)
        .borderRadius(6)
        .borderWidth(1)
        .borderColor(palette().input)
        .onSelect((index: number) => {
          const networks: ScannedNetwork[] = this.networks();
          if (index >= 0 && index < networks.length) {
            this.pickedNetwork = networks[index].ssid;
            this.networkPicked = true;
            this.scheduleRender();
          }
        })

      Row({ space: 4 }) {
        ForEach(SCAN_SPLITS, (split: string) => {
          Text(this.scanMapTitle(split))
            .fontSize(TEXT_XS)
            .fontWeight(this.scanSplit === split ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.scanSplit === split ? palette().foreground : palette().mutedForeground)
            .padding({ left: 8, right: 8, top: 2, bottom: 2 })
            .borderRadius(6)
            .borderWidth(1)
            .borderColor(this.scanSplit === split ? palette().brand : palette().border)
            .backgroundColor(this.scanSplit === split ? palette().brandSoft : palette().surface)
            .onClick(() => {
              this.scanSplit = split;
              this.scheduleRender();
            })
        }, (split: string) => split)
      }
      .margin({ top: 6 })
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }

  private networkOptions(): SelectOption[] {
    const out: SelectOption[] = [];
    for (const n of this.networks()) {
      out.push({ value: networkName(n.ssid) });
    }
    return out;
  }

  private selectedNetworkIndex(): number {
    const networks: ScannedNetwork[] = this.networks();
    const shown: ScannedNetwork | undefined = this.scanNetwork();
    if (shown === undefined) {
      return 0;
    }
    for (let i = 0; i < networks.length; i++) {
      if (networks[i].ssid === shown.ssid) {
        return i;
      }
    }
    return 0;
  }

  private selectedNetworkLabel(): string {
    const shown: ScannedNetwork | undefined = this.scanNetwork();
    return shown === undefined ? '' : networkName(shown.ssid);
  }

  @Builder
  private radiusBlock() {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Text(t('Radius'))
          .fontSize(TEXT_SM)
          .fontWeight(FontWeight.Medium)
          .fontColor(palette().foreground)
        HelpDot({
          help: t('How far each measurement reaches. Increase it until neighbouring spots merge into one surface; decrease it to see more detail. The automatic value is based on how spread out your points are.'),
        })
        Blank()
        Text(this.radiusReadout())
          .fontSize(TEXT_SM)
          .fontColor(palette().mutedForeground)
      }
      .width('100%')

      Slider({
        value: this.radiusValue(),
        min: 10,
        max: 800,
        step: 10,
        style: SliderStyle.OutSet,
      })
        .width('100%')
        .trackThickness(6)
        .trackColor(palette().secondary)
        .selectedColor(palette().brand)
        .blockColor('#FFFFFF')
        .blockBorderColor(palette().brand)
        .blockBorderWidth(2)
        .blockSize({ width: 16, height: 16 })
        .onChange((value: number, mode: SliderChangeMode) => {
          // The radius applies while it is dragged, so the spots visibly grow
          // and merge as the finger moves. The native renderer was made fast
          // enough for this (one pass per row instead of per pixel); only the
          // disk write waits for the release.
          this.radiusPx = Math.round(value);
          this.radiusAuto = false;
          this.dragging = true;
          AppStore.patchSettings({ radiusDivider: this.radiusPx });
          this.scheduleRender();
          if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
            this.dragging = false;
            AppStore.flushSettings();
          }
        })

      if (!this.radiusAuto) {
        Text(t('Back to automatic'))
          .fontSize(TEXT_XS)
          .fontColor(palette().brand)
          .onClick(() => {
            const doc: SurveyDocument | null = this.doc();
            this.radiusAuto = true;
            this.radiusPx = doc === null ? -1 : influenceRadius(doc).radius;
            AppStore.patchSettings({ radiusDivider: null });
            AppStore.flushSettings();
            this.scheduleRender();
          })
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }

  @Builder
  private gallery() {
    Column({ space: 16 }) {
      if (this.rev >= 0 && this.pointCount() === 0) {
        EmptyTile({
          title: t('No measurements yet'),
          body: t('Take a few measurements on the Floor plan tab and the heat maps appear here.'),
        })
      } else if (this.rendered.length === 0) {
        Column({ space: 6 }) {
          Column()
            .width('100%')
            .aspectRatio(4 / 3)
            .borderRadius(8)
            .borderWidth(1)
            .borderColor(palette().border)
            .backgroundColor(palette().muted)
        }
        .width('100%')
      } else {
        // Upstream is a CSS grid (Heatmaps.tsx: `grid gap-5` plus
        // `wanted.length <= 1 ? grid-cols-1 : md:grid-cols-2 2xl:grid-cols-3`),
        // so the column count follows the item count and the container width,
        // never a fixed percentage of the row. A single map therefore fills the
        // column; a fixed width('48%') shrank it to 534vp where the desktop
        // draws 1112px.
        Column({ space: 20 }) {
          ForEach(this.mapRows(), (row: MapRender[]) => {
            Row({ space: 20 }) {
              // The key has to change when a map is re-rendered, or ForEach
              // reuses the tile it already has and never re-invokes
              // `mapTile`, so the tile keeps the `MapRender` from the previous
              // render and the new raster is never shown: the slider moved, the
              // number under it changed, the picture did not.
              ForEach(row, (item: MapRender) => {
                this.mapTile(item)
              }, (item: MapRender) => `${item.spec.key}|${item.basePath}`)
              // keep the tiles of an incomplete last row at their column width
              ForEach(this.padSlots(row.length), () => {
                Blank()
                  .layoutWeight(1)
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          }, (row: MapRender[]) => row.length > 0 ? `${row[0].spec.key}|${row[0].basePath}` : 'row')
        }
        .width('100%')
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }

  /**
   * The grid's column count, mirroring the upstream classes: one map fills the
   * row (`grid-cols-1`), otherwise two columns from the `md` breakpoint (768px)
   * and three from `2xl` (1536px). Below `md` it stays a single column, which is
   * what a phone-width window would get.
   *
   * The breakpoints are measured against the window, because that is what
   * Tailwind's media queries see. Measuring the gallery instead made a 900px
   * window collapse to one column where the web shows two: the sidebar takes
   * 256+24px, leaving ~572 for a gallery that then fails the 768 test.
   */
  private mapColumns(): number {
    if (this.rendered.length <= 1) {
      return 1;
    }
    if (this.windowWidth >= 1536) {
      return 3;
    }
    return this.windowWidth >= 768 ? 2 : 1;
  }

  /** The prepared maps sliced into rows of `mapColumns()` items. */
  private mapRows(): MapRender[][] {
    const cols: number = this.mapColumns();
    const rows: MapRender[][] = [];
    for (let i = 0; i < this.rendered.length; i += cols) {
      rows.push(this.rendered.slice(i, i + cols));
    }
    return rows;
  }

  /** Empty slots needed to keep an incomplete last row's tiles at column width. */
  private padSlots(filled: number): number[] {
    const cols: number = this.mapColumns();
    const missing: number = cols - filled;
    const slots: number[] = [];
    for (let i = 0; i < missing; i++) {
      slots.push(i);
    }
    return slots;
  }

  @Builder
  private mapTile(item: MapRender) {
    Column({ space: 6 }) {
      if (item.error !== '') {
        EmptyTile({ title: item.title, body: item.error })
      } else {
        HeatmapTileView({
          item: item,
          asPercentage: this.asPercentage,
          showControls: true,
          onEnlarge: () => {
            this.enlargedKey = item.spec.key;
          },
        })
      }
      Row() {
        Text(item.title)
          .fontSize(TEXT_SM)
          .fontWeight(FontWeight.Medium)
          .fontColor(palette().foreground)
        Blank()
        Text(pointsCount(item.count))
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
      }
      .width('100%')
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
  }

  /**
   * The enlarged view, as upstream's Dialog: `w-[min(96vw,1400px)]
   * max-h-[92vh] max-w-none p-4 sm:p-6`, a white `bg-background` card with
   * `border`, `sm:rounded-lg` and the close X at `right-4 top-4`.
   *
   * Upstream sizes the dialog in CSS pixels against the window; here the
   * window is in vp, and the 1400px cap only matters on a very wide screen —
   * 96% of the window is what the 2in1 and the tablet both get.
   */
  @Builder
  private enlargeBuilder() {
    // The backdrop: `bg-foreground/40 backdrop-blur-[2px]` (dialog.tsx). A
    // bindContentCover's own background is transparent, so without this the
    // tab stayed fully legible behind the dialog.
    Column() {
      Column() {
        Stack({ alignContent: Alignment.TopEnd }) {
          Column() {
            if (this.enlargedItem() !== undefined) {
              EnlargedHeatmap({
                item: this.enlargedItem() as MapRender,
                asPercentage: this.asPercentage,
              })
            } else {
              Text(t('No image to show.'))
                .fontSize(TEXT_SM)
                .fontColor(palette().mutedForeground)
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ top: 40 })
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          // `p-4 sm:p-6`: a narrow window pads 16, anything from 640 on pads 24
          .padding(this.windowWidth >= 640 ? 24 : 16)

          // DialogContent's own close button: `absolute right-4 top-4`, h-4 w-4,
          // at 70% opacity until hovered. It sits outside the dialog's padding,
          // 16 from the edge, which is why it is a sibling of the padded
          // content rather than a child of it.
          IconButton({
            path: X,
            buttonSize: 24,
            iconSize: 16,
            color: palette().foreground,
            onTap: () => {
              this.enlargedKey = '';
            },
          })
            .margin({ top: 16, right: 16 })
            .opacity(0.7)
        }
        .width('100%')
      }
      // `w-[min(96vw,1400px)]`: the backdrop fills the window, so 96% of it is
      // 96vw, and the 1400 cap only bites on a very wide screen.
      .width('96%')
      .constraintSize({ maxWidth: 1400, maxHeight: '92%' })
      .alignItems(HorizontalAlign.Start)
      .backgroundColor(palette().background)
      .borderRadius(8)
      .borderWidth(1)
      .borderColor(palette().border)
      .shadow({ radius: 24, color: '#33000000', offsetY: 8 })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(withAlpha(palette().foreground, 0.4))
  }

  private enlargedItem(): MapRender | undefined {
    for (const item of this.rendered) {
      if (item.spec.key === this.enlargedKey) {
        return item;
      }
    }
    return undefined;
  }
}
