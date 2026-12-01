/**
 * FloorplanTab.ets - the Floor plan tab: the plan on its dotted plate, the
 * measurements as dots with their signal, access point markers, zoom and
 * pan, and the click that starts a measurement. Ported from
 * src/components/Floorplan.tsx and src/components/ZoomPanViewport.tsx.
 */
import { image } from '@kit.ImageKit';
import { AppStore } from '../store/AppStore';
import { SurveyStore } from '../store/SurveyStore';
import {
  AccessPoint,
  AccessPointIcon,
  IperfTestProperty,
  NearbyNetwork,
  SurveyDocument,
  SurveyPoint,
  WifiResults,
} from '../model/Types';
import { SurveyPointPatch } from '../model/Types';
import {
  AppButton,
  AppInput,
  AppSwitch,
  AppIcon,
  HelpDot,
  IconButton,
  ModalFrame,
  TEXT_LG,
  TEXT_SM,
  TEXT_XS,
  palette,
  vpRatio,
} from '../components/Ui';
import { getColorAt, Rgba, rgbaToString } from '../heatmap/Gradient';
import {
  CHART_AREA,
  CIRCLE_ALERT,
  FLASK_CONICAL,
  FOOTPRINTS,
  MAXIMIZE,
  MOUSE_POINTER_CLICK,
  CHEVRON_DOWN,
  ROUTER,
  TRASH_2,
  X,
  ZOOM_IN,
  ZOOM_OUT,
} from '../common/Icons';
import {
  accessPointName as apDisplayName,
  cleanAccessPointNote,
  cleanPointLabel,
} from '../model/Schema';
import {
  AP_HUES,
  apHues,
  apNameFor,
  formatDateTime,
  formatMacAddress,
  formatZoom,
  newAccessPoint,
  pointName,
  snrOf,
  validNoise,
} from '../model/Format';
import { networkName } from '../model/NearbyNetworks';
import { Measurement } from '../wifi/Measurement';
import { MeasurementPanelView } from '../components/MeasurementPanelView';
import { POINT_LABEL_MAX } from '../model/Defaults';
import { getLogger } from '../common/Log';
import { fill, t } from '../common/I18n';

const logger = getLogger('floorplan');

/**
 * The label's em floor, in plan pixels, before the fit and zoom divisions.
 *
 * These are the web app's own numbers (Floorplan.tsx `markerSizes`): 11 px
 * minimum, 1.2% of the plan's width, and 11 CSS px at fit — whichever is
 * largest, then divided by zoom so the label keeps its on-screen size as the
 * plan is magnified. Note the marker radius uses the same shape with 7 /
 * 0.8% / 9, so `font / R` is NOT a constant (1.5, 1.22 or 1.57 depending on
 * which term binds); that is why this is a separate formula rather than a
 * multiple of the radius.
 */
const LABEL_MIN_PLAN: number = 11;
const LABEL_WIDTH_RATIO: number = 0.012;
const LABEL_MIN_AT_FIT: number = 11;

/** The icons a marker can have, in the order the picker shows them. */
export const ACCESS_POINT_ICON_NAMES: string[] = ['router', 'wifi', 'tower'];

/**
 * The Lucide paths of a marker's icon, on the 24x24 grid the web app draws
 * them on (ACCESS_POINT_ICONS in lib/access-points.ts). "router" is the
 * default when a marker names no icon.
 */
export function accessPointIconPaths(icon: AccessPointIcon | undefined): string[] {
  switch (icon) {
    case 'wifi':
      return [
        'M12 20h.01',
        'M2 8.82a15 15 0 0 1 20 0',
        'M5 12.859a10 10 0 0 1 14 0',
        'M8.5 16.429a5 5 0 0 1 7 0',
      ];
    case 'tower':
      return [
        'M4.9 16.1C1 12.2 1 5.8 4.9 1.9',
        'M7.8 4.7a6.14 6.14 0 0 0-.8 7.5',
        'M10 9a2 2 0 1 0 4 0a2 2 0 1 0-4 0',
        'M16.2 4.8c2 2 2.26 5.11.8 7.47',
        'M19.1 1.9a9.96 9.96 0 0 1 0 14.1',
        'M9.5 18h5',
        'm8 22 4-11 4 11',
      ];
    default:
      return [
        'M4 14h16a2 2 0 0 1 2 2v4a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2v-4a2 2 0 0 1 2-2z',
        'M6.01 18H6',
        'M10.01 18H10',
        'M15 10v4',
        'M17.84 7.17a4 4 0 0 0-5.66 0',
        'M20.66 4.34a8 8 0 0 0-11.31 0',
      ];
  }
}

/** "Router", "Mesh node or extender", "Outdoor access point". */
export function accessPointIconLabel(icon: AccessPointIcon | undefined): string {
  switch (icon) {
    case 'wifi':
      return t('Mesh node or extender');
    case 'tower':
      return t('Outdoor access point');
    default:
      return t('Router');
  }
}

/** Enough measurements for a good map; the next-step hint stops there. */
const AP_NOTE_ID: string = 'ap-note-field';
const ENOUGH_POINTS: number = 12;
const MIN_ZOOM: number = 1;
const MAX_ZOOM: number = 8;
const ZOOM_STEPS: number[] = [1, 1.5, 2, 3, 4, 6, 8];

interface ViewState {
  zoom: number;
  cx: number;
  cy: number;
}

interface SelectionState {
  kind: string; // "point" | "accessPoint"
  id: string;
  path: string;
}

export class FloorplanTabState {
  static lastSelection: SelectionState | null = null;
}

@Component
export struct FloorplanTab {
  /** 0 light, 1 dark: a changed value re-renders the palette */
  @Prop theme: number = 0;

  @State private frameW: number = 0;
  @State private frameH: number = 0;
  @State private zoom: number = 1;
  @State private cx: number = 0;
  @State private cy: number = 0;
  @State private imageReady: boolean = false;
  @State private imageError: string = '';
  @State private selectedKind: string = '';
  @State private selectedId: string = '';
  @State private placing: boolean = false;
  @State private editingLabel: boolean = false;
  @State private labelDraft: string = '';
  @State private apNameDraft: string = '';
  private apSaveTimer: number = -1;
  /** the selected access point's position, mirrored so the panel repaints */
  @State private apX: number = 0;
  @State private apY: number = 0;
  /** the access point the finger is dragging, and where it started */
  private dragApId: string = '';
  private dragApFromX: number = 0;
  private dragApFromY: number = 0;
  @State private apNoteDraft: string = '';
  @State private apIconDraft: string = 'router';
  /** the point details' list of access points in range is open */
  @State private nearbyOpen: boolean = false;
  @State private confirmDeletePoint: boolean = false;
  @State private confirmDeleteAp: boolean = false;
  @State private measuredW: number = 0;
  @State private measuredH: number = 0;
  @StorageLink('rev') @Watch('onStoreChanged') rev: number = 0;
  @StorageLink('windowHeight') @Watch('onWindowResized') windowHeight: number = 800;

  private planImage: image.PixelMap | null = null;
  private loadedName: string = '';
  private availableW: number = 0;
  private availableH: number = 0;
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  /** the dotted plate behind the plan: a 16vp grid of 1vp dots */
  private plateCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private plateW: number = 0;
  private plateH: number = 0;

  /**
   * The web's `survey-plate` utility (globals.css:89-94) is
   * `radial-gradient(hsl(var(--plate-dot)) 1px, transparent 1px)` tiled at
   * 16px. ArkUI has no radial-gradient background, so the same grid is drawn
   * on a canvas: one 1vp dot at the centre of every 16vp cell, i.e. starting
   * at (8,8). The plate colour stays on the Column underneath.
   */
  private drawPlate(): void {
    if (this.plateW <= 0 || this.plateH <= 0) {
      return;
    }
    this.plateCtx.clearRect(0, 0, this.plateW, this.plateH);
    this.plateCtx.fillStyle = palette().plateDot;
    for (let y = 8; y < this.plateH; y += 16) {
      for (let x = 8; x < this.plateW; x += 16) {
        this.plateCtx.fillRect(x - 0.5, y - 0.5, 1, 1);
      }
    }
  }

  aboutToAppear(): void {
    this.syncPlan();
  }

  onWindowResized(): void {
    this.computeFrame();
    this.redraw();
  }

  onStoreChanged(): void {
    if (this.planName() !== this.loadedName) {
      this.syncPlan();
      return;
    }
    this.redraw();
    // the palette may have flipped with the theme
    this.drawPlate();
  }

  private doc(): SurveyDocument | null {
    return AppStore.doc;
  }

  private planName(): string {
    const doc: SurveyDocument | null = this.doc();
    return doc === null ? '' : doc.floorplanImageName;
  }

  /** Decode the current floor plan; resets the view when it changes. */
  private syncPlan(): void {
    const name: string = this.planName();
    if (name === '') {
      this.imageReady = false;
      this.imageError = '';
      return;
    }
    if (name === this.loadedName && this.imageReady) {
      this.redraw();
      return;
    }
    this.loadedName = name;
    this.imageError = '';
    const path: string = SurveyStore.mediaPath(name);
    try {
      const source = image.createImageSource(path);
      const info = source.getImageInfoSync();
      this.measuredW = info.size.width;
      this.measuredH = info.size.height;
      const decodeOptions: image.DecodingOptions = {
        desiredSize: { width: this.measuredW, height: this.measuredH },
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888,
      };
      source.createPixelMap(decodeOptions).then((pixelMap: image.PixelMap) => {
        if (this.planImage !== null) {
          this.planImage.release();
        }
        this.planImage = pixelMap;
        this.imageReady = true;
        this.zoom = 1;
        this.cx = this.measuredW / 2;
        this.cy = this.measuredH / 2;
        this.recordDimensions();
        this.computeFrame();
        this.redraw();
      }).catch((err: Error) => {
        logger.error(`Decoding the floor plan failed: ${err.message}`);
        this.imageError = fill(t('The floor plan "{name}" could not be loaded. Pick another one at the top of the page.'),
          { 'name': name });
      });
    } catch (e) {
      logger.error(`Reading the floor plan failed: ${e instanceof Error ? e.message : String(e)}`);
      this.imageError = `The floor plan "${name}" could not be loaded. Pick another one at the top of the page.`;
    }
  }

  /** The survey's dimensions are the plan's natural pixel size. */
  private recordDimensions(): void {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null || this.measuredW <= 0 || this.measuredH <= 0) {
      return;
    }
    if (doc.dimensions.width !== this.measuredW || doc.dimensions.height !== this.measuredH) {
      AppStore.patchSettings({
        dimensions: { width: this.measuredW, height: this.measuredH },
      });
      AppStore.flushSettings();
    }
  }

  private availableHeight(): number {
    return Math.max(240, this.windowHeight - 250);
  }

  private fit(): number {
    if (this.measuredW <= 0 || this.measuredH <= 0 || this.availableW <= 0) {
      return 1;
    }
    const maxW: number = Math.max(1, this.availableW);
    const maxH: number = this.availableHeight();
    const s: number = Math.min(maxW / this.measuredW, maxH / this.measuredH);
    return s > 0 && Number.isFinite(s) ? s : 1;
  }

  private computeFrame(): void {
    if (this.availableW <= 0 || this.measuredW <= 0) {
      return;
    }
    const fit: number = this.fit();
    this.frameW = Math.max(1, Math.round(this.measuredW * fit));
    this.frameH = Math.max(1, Math.round(this.measuredH * fit));
  }

  private view(): ViewState {
    return { zoom: this.clampZoom(this.zoom), cx: this.cx, cy: this.cy };
  }

  private clampZoom(zoom: number): number {
    if (!Number.isFinite(zoom)) {
      return MIN_ZOOM;
    }
    return Math.min(MAX_ZOOM, Math.max(MIN_ZOOM, zoom));
  }

  private clampView(view: ViewState): ViewState {
    const zoom: number = this.clampZoom(view.zoom);
    const hw: number = this.measuredW / (2 * zoom);
    const hh: number = this.measuredH / (2 * zoom);
    const cx: number = Number.isFinite(view.cx)
      ? Math.min(this.measuredW - hw, Math.max(hw, view.cx)) : this.measuredW / 2;
    const cy: number = Number.isFinite(view.cy)
      ? Math.min(this.measuredH - hh, Math.max(hh, view.cy)) : this.measuredH / 2;
    return { zoom: zoom, cx: cx, cy: cy };
  }

  private viewTransform(): Transform {
    const fit: number = this.fit();
    const scale: number = fit * this.zoom;
    return {
      scale: scale,
      offsetX: this.frameW / 2 - this.cx * scale,
      offsetY: this.frameH / 2 - this.cy * scale,
    };
  }

  private toImage(p: number[]): number[] {
    const t: Transform = this.viewTransform();
    return [(p[0] - t.offsetX) / t.scale, (p[1] - t.offsetY) / t.scale];
  }

  private toFrame(x: number, y: number): number[] {
    const t: Transform = this.viewTransform();
    return [t.offsetX + x * t.scale, t.offsetY + y * t.scale];
  }

  private markerRadius(): number {
    const fit: number = this.fit();
    const value: number = Math.max(7, 0.008 * this.measuredW, 9 / fit);
    return value / this.zoom;
  }

  private markerPad(): number {
    const fit: number = this.fit();
    const value: number = Math.max(2, 0.004 * this.measuredW, 2.5 / fit);
    return value / this.zoom;
  }

  /**
   * The label's em, in plan units — the web app's `markerSizes().font`
   * verbatim: the largest of a floor, a share of the plan's width, and a
   * floor expressed at fit, then divided by zoom.
   *
   * Verified against the running upstream Windows app: its dots are 17 px
   * across and their percentages 8 px of ink, so the label is 0.47 of the
   * dot — not a fixed multiple. On the 2in1 emulator `fit` is 0.585, so the
   * fit term binds for both (11 / 0.585 vs 9 / 0.585, i.e. 18.8 vs 15.4),
   * giving font / R = 1.22 and the same 0.43-of-dot weight on screen.
   */
  private labelPlan(): number {
    const fit: number = this.fit();
    const value: number = Math.max(LABEL_MIN_PLAN, LABEL_WIDTH_RATIO * this.measuredW,
      LABEL_MIN_AT_FIT / (fit > 0 ? fit : 1));
    return value / this.zoom;
  }

  /**
   * The label's `ctx.font`, ready to hand to the canvas.
   *
   * The plan unit is density-independent, so only the density is applied
   * here. The transform's `scale` must NOT be applied: `ctx.scale()` scales
   * the font along with everything else. Measured on the 2in1 emulator, a
   * `36px` font under `scale = 0.585` drew a 21 px em (16 px of ink), which
   * is the 0.43-of-dot weight the web app shows. An earlier version also
   * multiplied by `scale` here, counting it twice and shrinking the labels
   * by that 0.585 factor.
   */
  private labelFont(): string {
    const device: number = Math.round(this.labelPlan() * vpRatio());
    return `${device > 1 ? device : 1}px`;
  }

  private redraw(): void {
    if (this.frameW <= 0 || this.frameH <= 0) {
      return;
    }
    const ctx = this.ctx;
    ctx.clearRect(0, 0, this.frameW, this.frameH);
    ctx.fillStyle = '#ffffff';
    ctx.fillRect(0, 0, this.frameW, this.frameH);
    if (this.planImage === null) {
      return;
    }
    const t: Transform = this.viewTransform();
    ctx.save();
    ctx.translate(t.offsetX, t.offsetY);
    ctx.scale(t.scale, t.scale);
    ctx.drawImage(this.planImage, 0, 0, this.measuredW, this.measuredH);
    this.drawPoints(ctx);
    this.drawAccessPoints(ctx);
    ctx.restore();
  }

  private drawPoints(ctx: CanvasRenderingContext2D): void {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null) {
      return;
    }
    const R: number = this.markerRadius();
    const font: number = this.labelPlan();
    const pad: number = this.markerPad();
    const labelOffset: number = R * 1.9;
    for (const point of doc.surveyPoints) {
      const wifi = point.wifiData;
      if (wifi === null || wifi === undefined) {
        continue;
      }
      const colour: Rgba = getColorAt(wifi.signalStrength / 100, doc.gradient);
      const fill: string = point.isEnabled
        ? rgbaToString(colour.r, colour.g, colour.b, 1)
        : 'rgba(160, 165, 175, 0.9)';
      ctx.beginPath();
      ctx.arc(point.x, point.y, R, 0, Math.PI * 2);
      ctx.fillStyle = fill;
      ctx.fill();
      ctx.lineWidth = R * 0.18;
      ctx.strokeStyle = 'rgba(20, 24, 33, 0.65)';
      if (!point.isEnabled) {
        ctx.setLineDash([R * 0.6, R * 0.5]);
      } else {
        ctx.setLineDash([]);
      }
      ctx.stroke();
      ctx.setLineDash([]);
      if (this.selectedKind === 'point' && this.selectedId === point.id) {
        ctx.beginPath();
        ctx.arc(point.x, point.y, R * 1.5, 0, Math.PI * 2);
        ctx.lineWidth = R * 0.25;
        ctx.strokeStyle = '#6D54CF';
        ctx.stroke();
      }
      const text: string = `${Math.round(wifi.signalStrength)}%`;
      ctx.font = `600 ${this.labelFont()} sans-serif`;
      ctx.textAlign = 'center';
      ctx.textBaseline = 'top';
      // measureText() answers in the same user units `ctx.font` was given,
      // so the density is the only difference from plan pixels.
      const textWidth: number = ctx.measureText(text).width / vpRatio();
      const width: number = textWidth + pad * 2;
      const height: number = font * 1.25 + pad * 2;
      const top: number = point.y + labelOffset;
      ctx.fillStyle = 'rgba(255, 255, 255, 0.85)';
      ctx.beginPath();
      ctx.roundRect(point.x - width / 2, top, width, height, pad);
      ctx.fill();
      ctx.fillStyle = point.isEnabled ? '#14181f' : '#6b7280';
      ctx.fillText(text, point.x, top + pad);
    }
  }

  private drawAccessPoints(ctx: CanvasRenderingContext2D): void {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null) {
      return;
    }
    const R: number = this.markerRadius();
    const size: number = R * 2.8;
    const half: number = size / 2;
    const font: number = this.labelPlan();
    for (const ap of doc.accessPoints) {
      const selected: boolean = this.selectedKind === 'accessPoint' && this.selectedId === ap.id;
      if (selected) {
        ctx.beginPath();
        ctx.roundRect(ap.x - half * 1.45, ap.y - half * 1.45, size * 1.45, size * 1.45, size * 0.38);
        ctx.lineWidth = size * 0.12;
        ctx.strokeStyle = '#6D54CF';
        ctx.stroke();
      }
      ctx.beginPath();
      ctx.roundRect(ap.x - half, ap.y - half, size, size, size * 0.24);
      ctx.fillStyle = '#14181f';
      ctx.fill();
      ctx.lineWidth = size * 0.08;
      ctx.strokeStyle = '#ffffff';
      ctx.stroke();
      const icon: number = size * 0.72;
      const k: number = icon / 24;
      ctx.save();
      ctx.translate(ap.x - icon / 2, ap.y - icon / 2 - k);
      ctx.scale(k, k);
      ctx.strokeStyle = '#ffffff';
      ctx.lineWidth = 2;
      ctx.lineCap = 'round';
      ctx.lineJoin = 'round';
      const paths: string[] = accessPointIconPaths(ap.icon);
      for (const commands of paths) {
        ctx.stroke(new Path2D(commands));
      }
      ctx.restore();
      const label: string = apDisplayName(ap);
      const pad: number = font * 0.3;
      ctx.font = `600 ${this.labelFont()} sans-serif`;
      ctx.textAlign = 'center';
      ctx.textBaseline = 'top';
      const chipWidth: number = ctx.measureText(label).width / vpRatio() + pad * 2;
      const chipHeight: number = font * 1.25 + pad * 2;
      const top: number = ap.y + half + size * 0.25;
      ctx.fillStyle = 'rgba(20, 24, 31, 0.85)';
      ctx.beginPath();
      ctx.roundRect(ap.x - chipWidth / 2, top, chipWidth, chipHeight, pad);
      ctx.fill();
      ctx.fillStyle = '#ffffff';
      ctx.fillText(label, ap.x, top + pad);
    }
  }

  /* ---------- interaction ---------- */

  private hitAp(imageX: number, imageY: number): AccessPoint | null {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null) {
      return null;
    }
    const R: number = this.markerRadius();
    const half: number = R * 2.8 / 2;
    const t: Transform = this.viewTransform();
    const tolerance: number = Math.max(half * 1.15, 14 / t.scale);
    for (let i = doc.accessPoints.length - 1; i >= 0; i--) {
      const ap: AccessPoint = doc.accessPoints[i];
      if (Math.abs(imageX - ap.x) <= tolerance && Math.abs(imageY - ap.y) <= tolerance) {
        return ap;
      }
    }
    return null;
  }

  private hitPoint(imageX: number, imageY: number): SurveyPoint | null {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null) {
      return null;
    }
    const R: number = this.markerRadius();
    const t: Transform = this.viewTransform();
    const tolerance: number = Math.max(R * 1.6, 14 / t.scale);
    let best: SurveyPoint | null = null;
    let bestDistance: number = Number.POSITIVE_INFINITY;
    for (const point of doc.surveyPoints) {
      const dx: number = imageX - point.x;
      const dy: number = imageY - point.y;
      const distance: number = Math.sqrt(dx * dx + dy * dy);
      if (distance <= tolerance && distance < bestDistance) {
        best = point;
        bestDistance = distance;
      }
    }
    return best;
  }

  private onTapAt(x: number, y: number): void {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null || this.planImage === null) {
      return;
    }
    const p: number[] = this.toImage([x, y]);
    const imageX: number = p[0];
    const imageY: number = p[1];
    if (this.placing) {
      this.placeAccessPoint(imageX, imageY);
      return;
    }
    if (this.selectedId !== '') {
      // a click on empty plan only closes the details popup
      this.closeSelection();
      return;
    }
    const ap: AccessPoint | null = this.hitAp(imageX, imageY);
    if (ap !== null) {
      this.selectedKind = 'accessPoint';
      this.selectedId = ap.id;
      this.apNameDraft = ap.name;
      this.apNoteDraft = ap.note !== undefined ? ap.note : '';
      this.apIconDraft = ap.icon !== undefined ? ap.icon : 'router';
      this.apX = ap.x;
      this.apY = ap.y;
      return;
    }
    const point: SurveyPoint | null = this.hitPoint(imageX, imageY);
    if (point !== null) {
      this.selectedKind = 'point';
      this.selectedId = point.id;
      this.labelDraft = point.label !== undefined ? point.label : '';
      this.editingLabel = false;
      return;
    }
    if (Measurement.running) {
      return;
    }
    Measurement.start(AppStore.surveyName, Math.round(imageX), Math.round(imageY));
  }

  private placeAccessPoint(x: number, y: number): void {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null) {
      return;
    }
    const ap: AccessPoint = newAccessPoint(doc.accessPoints, x, y);
    const aps: AccessPoint[] = [];
    for (const existing of doc.accessPoints) {
      aps.push(existing);
    }
    aps.push(ap);
    AppStore.setAccessPoints(aps);
    this.placing = false;
    this.selectedKind = 'accessPoint';
    this.selectedId = ap.id;
    this.apNameDraft = ap.name;
    this.apNoteDraft = '';
    this.apIconDraft = 'router';
  }

  private closeSelection(): void {
    this.selectedKind = '';
    this.selectedId = '';
    this.editingLabel = false;
  }

  private selectedPoint(): SurveyPoint | null {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null || this.selectedKind !== 'point') {
      return null;
    }
    for (const p of doc.surveyPoints) {
      if (p.id === this.selectedId) {
        return p;
      }
    }
    return null;
  }

  private selectedAp(): AccessPoint | null {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null || this.selectedKind !== 'accessPoint') {
      return null;
    }
    for (const ap of doc.accessPoints) {
      if (ap.id === this.selectedId) {
        return ap;
      }
    }
    return null;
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
    this.zoom = this.clampZoom(target);
    const view: ViewState = this.clampView({ zoom: this.zoom, cx: this.cx, cy: this.cy });
    this.cx = view.cx;
    this.cy = view.cy;
    this.redraw();
  }

  private resetView(): void {
    this.zoom = 1;
    this.cx = this.measuredW / 2;
    this.cy = this.measuredH / 2;
    this.redraw();
  }

  /* ---------- the view ---------- */

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Text('')
        .width(0)
        .height(0)
        .visibility(Visibility.None)
        .id('rev-' + this.rev)
      Column({ space: 16 }) {
        Row() {
          Column({ space: 2 }) {
            Text(t('Floor plan'))
              .fontSize(TEXT_LG)
              .fontWeight(FontWeight.Medium)
              .fontColor(palette().foreground)
            Text(t('Stand where you want to measure, then click that spot on the plan. Click a dot to see its details. Drag to move around a zoomed plan.'))
              .fontSize(TEXT_SM)
              .fontColor(palette().mutedForeground)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Row({ space: 8 }) {
            if (AppStore.status.mockMode) {
              AppButton({
                label: t('Add sample points'),
                variant: 'outline',
                small: true,
                iconPath: FLASK_CONICAL,
                disabled: !this.imageReady || Measurement.running,
                onTap: () => {
                  this.addSamplePoints();
                },
              })
            }
            AppButton({
              label: this.placing ? t('Cancel') : t('Add access point'),
              variant: this.placing ? 'default' : 'outline',
              small: true,
              iconPath: ROUTER,
              disabled: !this.imageReady,
              onTap: () => {
                this.closeSelection();
                this.placing = !this.placing;
              },
            })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Bottom)

        if (this.rev >= 0 && this.imageError !== '') {
          Row({ space: 8 }) {
            AppIcon({ path: CIRCLE_ALERT, iconSize: 16, color: palette().destructive })
            Text(this.imageError)
              .fontSize(TEXT_SM)
              .fontColor(palette().destructive)
              .layoutWeight(1)
          }
          .width('100%')
          .padding(12)
          .backgroundColor(withAlphaString(palette().destructive, 0.1))
          .borderRadius(6)
          .borderWidth(1)
          .borderColor(withAlphaString(palette().destructive, 0.4))
        }

        // the plate
        Stack({ alignContent: Alignment.TopStart }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor(palette().plate)

          Canvas(this.plateCtx)
            .width('100%')
            .height('100%')
            .onReady(() => {
              this.drawPlate();
            })

          if (!this.imageReady) {
            Column() {
              Text(t('Loading floor plan'))
                .fontSize(TEXT_SM)
                .fontColor(palette().mutedForeground)
            }
            .width('100%')
            .aspectRatio(2)
            .justifyContent(FlexAlign.Center)
          } else {
            Column() {
              Stack() {
              Canvas(this.ctx)
                .width(this.frameW)
                .height(this.frameH)
                .backgroundColor('#FFFFFF')
                .borderRadius(6)
                .clip(true)
                .onReady(() => {
                  this.redraw();
                })
                .gesture(
                  GestureGroup(GestureMode.Exclusive,
                    TapGesture({ count: 1 })
                      .onAction((event: GestureEvent) => {
                        if (event.fingerList.length > 0) {
                          const localX: number = event.fingerList[0].localX;
                          const localY: number = event.fingerList[0].localY;
                          this.onTapAt(localX, localY);
                        }
                      }),
                    PanGesture({ fingers: 1 })
                      .onActionUpdate((event: GestureEvent) => {
                        if (this.dragApId !== '') {
                          this.dragAccessPoint(event.offsetX, event.offsetY);
                          return;
                        }
                        if (this.zoom <= MIN_ZOOM) {
                          return;
                        }
                        const fit: number = this.fit();
                        const scale: number = fit * this.zoom;
                        const view: ViewState = this.clampView({
                          zoom: this.zoom,
                          cx: this.cx - event.offsetX / scale,
                          cy: this.cy - event.offsetY / scale,
                        });
                        // offsets are incremental in ArkUI: translate from the last position
                        this.cx = this.cx - (event.offsetX - this.lastPanX) / scale;
                        this.cy = this.cy - (event.offsetY - this.lastPanY) / scale;
                        this.lastPanX = event.offsetX;
                        this.lastPanY = event.offsetY;
                        const clamped = this.clampView({ zoom: this.zoom, cx: this.cx, cy: this.cy });
                        this.cx = clamped.cx;
                        this.cy = clamped.cy;
                        this.redraw();
                      })
                      .onActionStart((event: GestureEvent) => {
                        this.lastPanX = 0;
                        this.lastPanY = 0;
                        this.dragApId = '';
                        if (this.placing || event.fingerList.length === 0) {
                          return;
                        }
                        const finger = event.fingerList[0];
                        const image: number[] = this.toImage([finger.localX, finger.localY]);
                        const ap: AccessPoint | null = this.hitAp(image[0], image[1]);
                        if (ap !== null) {
                          this.dragApId = ap.id;
                          this.dragApFromX = ap.x;
                          this.dragApFromY = ap.y;
                          this.selectedKind = 'accessPoint';
                          this.selectedId = ap.id;
                          this.apNameDraft = ap.name;
                          this.apNoteDraft = ap.note !== undefined ? ap.note : '';
                          this.apX = ap.x;
                          this.apY = ap.y;
                        }
                      })
                      .onActionEnd(() => {
                        if (this.dragApId === '') {
                          return;
                        }
                        this.dragApId = '';
                        this.saveApPositions();
                      }),
                    PinchGesture({ fingers: 2 })
                      .onActionUpdate((event: GestureEvent) => {
                        this.zoom = this.clampZoom(event.scale);
                        const clamped = this.clampView({ zoom: this.zoom, cx: this.cx, cy: this.cy });
                        this.cx = clamped.cx;
                        this.cy = clamped.cy;
                        this.redraw();
                      }),
                  ),
                )

              // zoom controls
              // upstream ZoomControls: one bordered popover holding h-7 w-7
              // buttons (28) that carry no border of their own — the buttons
              // only tint on hover — and h-4 w-4 icons (16), lucide's own box,
              // so the mark keeps its 20/24 ink ratio instead of being shrunk.
              Row({ space: 2 }) {
                IconButton({
                  path: ZOOM_OUT,
                  buttonSize: 28,
                  iconSize: 16,
                  bg: '#00000000',
                  disabled: this.zoom <= MIN_ZOOM,
                  onTap: () => {
                    this.stepZoom(-1);
                  },
                })
                Text(formatZoom(this.zoom))
                  .fontSize(TEXT_XS)
                  .fontColor(palette().foreground)
                  .width(44)
                  .textAlign(TextAlign.Center)
                IconButton({
                  path: ZOOM_IN,
                  buttonSize: 28,
                  iconSize: 16,
                  bg: '#00000000',
                  disabled: this.zoom >= MAX_ZOOM,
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
                  onTap: () => {
                    this.resetView();
                  },
                })
              }
              .padding(2)
              .borderRadius(8)
              .backgroundColor(palette().popover)
              .borderWidth(1)
              .borderColor(palette().border)
              .position({ x: this.frameW - 130, y: 8 })
              .opacity(this.frameW > 160 ? 1 : 0)

              this.detailsOverlay()

              if (this.placing) {
                this.hintPill(t('Click where the access point is. Esc cancels.'))
              } else if (!Measurement.running && this.pointCount() < ENOUGH_POINTS) {
                this.nextStepHint()
              }
              }
              .width(this.frameW)
              .height(this.frameH)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
          }
        }
        .width('100%')
        .padding(20)
        .borderRadius(8)
        .borderWidth(1)
        .borderColor(palette().border)
        .onAreaChange((oldValue: Area, newValue: Area) => {
          this.availableW = Number(newValue.width) - 40;
          this.plateW = Number(newValue.width);
          this.plateH = Number(newValue.height);
          this.computeFrame();
          this.redraw();
          this.drawPlate();
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      // The revision is read here on purpose: AppStore.job is a plain static,
      // so a condition on it alone never marks this branch dirty when a job
      // starts or ends and the panel would never appear.
      if (this.rev >= 0 && AppStore.job !== null) {
        MeasurementPanelView()
          .margin({ right: 16, bottom: 16 })
          .width(352)
      }
    }
    .width('100%')
    .height('100%')
    .alignContent(Alignment.BottomEnd)
    .bindContentCover(this.confirmDeletePoint || this.confirmDeleteAp, this.confirmBuilder(), {
      modalTransition: ModalTransition.DEFAULT,
    })
  }

  private lastPanX: number = 0;
  private lastPanY: number = 0;

  @Builder
  private hintPill(text: string) {
    Row({ space: 8 }) {
      AppIcon({ path: ROUTER, iconSize: 16, color: palette().brand })
      Text(text)
        .fontSize(TEXT_SM)
        .fontColor(palette().foreground)
    }
    .padding({ left: 14, right: 14, top: 6, bottom: 6 })
    .borderRadius(20)
    .backgroundColor(withAlphaString(palette().popover, 0.95))
    .borderWidth(1)
    .borderColor(palette().border)
    .shadow({ radius: 8, color: '#22000000', offsetY: 2 })
    .position({ x: 0, y: 24 })
    .width('100%')
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  private nextStepHint() {
    Row({ space: 4 }) {
      if (this.pointCount() === 0) {
        AppIcon({ path: MOUSE_POINTER_CLICK, iconSize: 16, color: palette().brand })
        Text(t('Click where you are standing to take the first measurement'))
          .fontSize(TEXT_SM)
          .fontColor(palette().foreground)
      } else if (this.pointCount() < 3) {
        AppIcon({ path: FOOTPRINTS, iconSize: 16, color: palette().brand })
        Text(t('Now walk to another room and click where you are'))
          .fontSize(TEXT_SM)
          .fontColor(palette().foreground)
      } else {
        AppIcon({ path: CHART_AREA, iconSize: 16, color: palette().brand })
        Text(fill(t('{count} spots so far. A dozen or so, spread over the plan, make a good map.'),
            { 'count': String(this.pointCount()) }))
          .fontSize(TEXT_SM)
          .fontColor(palette().foreground)
        Text(t('See the heat map'))
          .fontSize(TEXT_SM)
          .fontColor(palette().brand)
          .fontWeight(FontWeight.Medium)
          .onClick(() => {
            AppStore.setTab(1);
          })
      }
    }
    .padding({ left: 14, right: 14, top: 6, bottom: 6 })
    .borderRadius(20)
    .backgroundColor(withAlphaString(palette().popover, 0.95))
    .borderWidth(1)
    .borderColor(palette().border)
    .shadow({ radius: 8, color: '#22000000', offsetY: 2 })
    .position({ x: 0, y: 24 })
    .width('100%')
    .justifyContent(FlexAlign.Center)
  }

  private pointCount(): number {
    const doc: SurveyDocument | null = this.doc();
    return doc === null ? 0 : doc.surveyPoints.length;
  }

  @Builder
  private detailsOverlay() {
    if (this.selectedPoint() !== null) {
      this.pointDetails(this.selectedPoint() as SurveyPoint)
    } else if (this.selectedAp() !== null) {
      this.apDetails(this.selectedAp() as AccessPoint)
    }
  }

  @Builder
  private pointDetails(point: SurveyPoint) {
    Column() {
      Row({ space: 8 }) {
        Circle()
          .width(12)
          .height(12)
          .fill(this.pointColour(point))
          .borderWidth(1)
          .borderColor('#33000000')
        if (this.editingLabel) {
          TextInput({ text: this.labelDraft, placeholder: point.id })
            .height(28)
            .layoutWeight(1)
            .fontSize(TEXT_SM)
            .maxLength(POINT_LABEL_MAX)
            .backgroundColor(palette().surface)
            .borderRadius(4)
            .borderWidth(1)
            .borderColor(palette().input)
            .onChange((value: string) => {
              this.labelDraft = value;
            })
            .onSubmit(() => {
              this.saveLabel();
            })
            .onBlur(() => {
              this.saveLabel();
            })
        } else {
          Text(pointName(point.id, point.label))
            .fontSize(TEXT_SM)
            .fontWeight(FontWeight.Medium)
            .fontColor(palette().foreground)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .onClick(() => {
              this.editingLabel = true;
              this.labelDraft = point.label !== undefined ? point.label : '';
            })
        }
        IconButton({
          path: X,
          buttonSize: 24,
          iconSize: 14,
          color: palette().mutedForeground,
          onTap: () => {
            this.closeSelection();
          },
        })
      }
      .width('100%')
      .padding({ left: 12, right: 8, top: 8, bottom: 8 })
      .border({ width: { bottom: 1 }, color: palette().border })

      Column({ space: 3 }) {
        this.detailRow(t('Signal'), `${point.wifiData.signalStrength}% (${point.wifiData.rssi} dBm)`)
        this.detailRow(t('Noise'), validNoise(point.wifiData.noise) !== null
          ? `${validNoise(point.wifiData.noise)} dBm` : '—')
        this.detailRow(t('Signal-to-noise'), snrOf(point.wifiData) !== null
          ? `${snrOf(point.wifiData)} dB` : '—')
        this.detailRow(t('Network'), point.wifiData.ssid !== '' ? point.wifiData.ssid : t('not available'))
        this.detailRow(t('Access point'), this.apNameOf(point))
        this.detailRow(t('Channel'), point.wifiData.channel
          ? `${point.wifiData.channel} (${point.wifiData.band} GHz)` : t('not available'))
        if (hasSpeed(point)) {
          this.detailRow(t('Download / upload'),
            `${mbpsOf(point.iperfData.tcpDownload)} / ${mbpsOf(point.iperfData.tcpUpload)} Mbps`)
        }
        if (point.iperfData.udpDownload !== null || point.iperfData.udpUpload !== null) {
          this.detailRow(t('Fixed rate (UDP)'),
            `${mbpsOf(point.iperfData.udpDownload)} / ${mbpsOf(point.iperfData.udpUpload)} Mbps`)
        }
        if (!hasSpeed(point)) {
          this.detailRow(t('Speed'), t('not measured'))
        }
        this.detailRow(t('Measured'), formatDateTime(point.timestamp))
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })

      if (point.nearby !== undefined) {
        Column({ space: 4 }) {
          Row({ space: 4 }) {
            Text(point.nearby.length === 1
              ? fill(t('{count} access point in range'), { 'count': String(point.nearby.length) })
              : fill(t('{count} access points in range'), { 'count': String(point.nearby.length) }))
              .fontSize(TEXT_XS)
              .fontColor(palette().mutedForeground)
            Blank()
            AppIcon({
              path: CHEVRON_DOWN,
              iconSize: 14,
              color: palette().mutedForeground,
            })
              .rotate({ angle: this.nearbyOpen ? 180 : 0 })
          }
          .width('100%')
          .onClick(() => {
            this.nearbyOpen = !this.nearbyOpen;
          })

          if (this.nearbyOpen) {
            Scroll() {
              Column({ space: 2 }) {
                ForEach(point.nearby, (n: NearbyNetwork) => {
                  Row({ space: 8 }) {
                    Text(this.apNameOfBssid(n.bssid) !== undefined
                      ? this.apNameOfBssid(n.bssid) as string
                      : networkName(n.ssid))
                      .fontSize(TEXT_XS)
                      .fontColor(palette().foreground)
                      .layoutWeight(1)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(`${n.band !== 0 ? `${n.band} GHz · ` : ''}${n.signalStrength}%`)
                      .fontSize(TEXT_XS)
                      .fontColor(palette().mutedForeground)
                  }
                  .width('100%')
                }, (n: NearbyNetwork) => n.bssid)
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
            }
            .constraintSize({ maxHeight: 144 })
            .scrollBar(BarState.Off)
            .width('100%')
          }
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .border({ width: { top: 1 }, color: palette().border })
      }

      Row() {
        Row({ space: 8 }) {
          AppSwitch({
            checked: point.isEnabled,
            onToggle: (value: boolean) => {
              AppStore.setPointEnabled(point.id, value);
            },
          })
          Text(point.isEnabled ? t('Used in heat maps') : t('Ignored'))
            .fontSize(TEXT_XS)
            .fontColor(palette().foreground)
        }
        Blank()
        AppButton({
          label: t('Delete'),
          variant: 'ghost',
          small: true,
          iconPath: TRASH_2,
          onTap: () => {
            this.confirmDeletePoint = true;
          },
        })
      }
      .width('100%')
      .padding({ left: 12, right: 8, top: 6, bottom: 6 })
      .border({ width: { top: 1 }, color: palette().border })
      .backgroundColor(withAlphaString(palette().muted, 0.4))
    }
    .width(288)
    .borderRadius(12)
    .backgroundColor(palette().popover)
    .borderWidth(1)
    .borderColor(palette().border)
    .shadow({ radius: 16, color: '#33000000', offsetY: 4 })
    .position(this.popupPosition(point.x, point.y))
  }

  @Builder
  private apDetails(ap: AccessPoint) {
    Column() {
      Row({ space: 8 }) {
        AppIcon({ path: ROUTER, iconSize: 16, color: palette().foreground })
        Text(t('Access point'))
          .fontSize(TEXT_SM)
          .fontWeight(FontWeight.Medium)
          .fontColor(palette().foreground)
          .layoutWeight(1)
        IconButton({
          path: X,
          buttonSize: 24,
          iconSize: 14,
          color: palette().mutedForeground,
          onTap: () => {
            this.closeSelection();
          },
        })
      }
      .width('100%')
      .padding({ left: 12, right: 8, top: 8, bottom: 8 })
      .border({ width: { bottom: 1 }, color: palette().border })

      Column({ space: 8 }) {
        Text(t('Name'))
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
        AppInput({
          text: this.apNameDraft,
          placeholder: t('Access point'),
          onChanged: (value: string) => {
            this.apNameDraft = value;
            this.scheduleApSave(ap);
          },
          onSubmit: () => {
            this.flushApSave(ap);
          },
        })
        Text(t('Icon'))
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
        Row({ space: 4 }) {
          ForEach(ACCESS_POINT_ICON_NAMES, (name: string) => {
            Text(accessPointIconLabel(name as AccessPointIcon))
              .fontSize(TEXT_XS)
              .fontColor(this.apIconDraft === name ? palette().foreground : palette().mutedForeground)
              .fontWeight(this.apIconDraft === name ? FontWeight.Medium : FontWeight.Normal)
              .padding({ left: 8, right: 8, top: 2, bottom: 2 })
              .borderRadius(6)
              .borderWidth(1)
              .borderColor(this.apIconDraft === name ? palette().brand : palette().border)
              .backgroundColor(this.apIconDraft === name ? palette().brandSoft : palette().surface)
              .onClick(() => {
                this.apIconDraft = name;
                this.scheduleApSave(ap);
              })
          }, (name: string) => name)
        }
        .width('100%')
        Text(t('Note'))
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
        TextArea({ text: this.apNoteDraft, placeholder: t('Model, height, which way the antennas point') })
          .id(AP_NOTE_ID)
          .focusable(true)
          .height(72)
          .fontSize(TEXT_SM)
          .backgroundColor(palette().surface)
          .borderRadius(6)
          .borderWidth(1)
          .borderColor(palette().input)
          .onChange((value: string) => {
            this.apNoteDraft = value;
            this.scheduleApSave(ap);
          })
          .onBlur(() => {
            this.flushApSave(ap);
          })
          .onClick(() => {
            focusControl.requestFocus(AP_NOTE_ID);
          })
        Text(`x ${this.apX}, y ${this.apY}`)
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
        Text(t('Drag the marker to move it. It does not change the heat maps.'))
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding(12)

      Row() {
        Blank()
        AppButton({
          label: t('Delete'),
          variant: 'ghost',
          small: true,
          iconPath: TRASH_2,
          onTap: () => {
            this.confirmDeleteAp = true;
          },
        })
      }
      .width('100%')
      .padding({ right: 8, bottom: 6 })
    }
    .width(288)
    .borderRadius(12)
    .backgroundColor(palette().popover)
    .borderWidth(1)
    .borderColor(palette().border)
    .shadow({ radius: 16, color: '#33000000', offsetY: 4 })
    .position(this.popupPosition(ap.x, ap.y))
  }

  @Builder
  private detailRow(label: string, value: string) {
    Row() {
      Text(label)
        .fontSize(TEXT_XS)
        .fontColor(palette().mutedForeground)
      Blank()
      Text(value)
        .fontSize(TEXT_XS)
        .fontColor(palette().foreground)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
  }

  private pointColour(point: SurveyPoint): string {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null) {
      return '#6D54CF';
    }
    const colour: Rgba = getColorAt(point.wifiData.signalStrength / 100, doc.gradient);
    return rgbaToString(colour.r, colour.g, colour.b, 1);
  }

  private apNameOfBssid(bssid: string): string | undefined {
    const doc: SurveyDocument | null = this.doc();
    return apNameFor(bssid, doc !== null ? doc.apMapping : undefined);
  }

  private apNameOf(point: SurveyPoint): string {
    const doc: SurveyDocument | null = this.doc();
    const name: string | undefined = doc !== null ? apNameFor(point.wifiData.bssid, doc.apMapping) : undefined;
    if (name !== undefined) {
      return name;
    }
    if (point.wifiData.bssid !== '') {
      return formatMacAddress(point.wifiData.bssid);
    }
    return t('not available');
  }

  private popupPosition(imageX: number, imageY: number): Position {
    const at: number[] = this.toFrame(imageX, imageY);
    const px: number = Math.min(Math.max(0, at[0]), this.frameW);
    const py: number = Math.min(Math.max(0, at[1]), this.frameH);
    const gap: number = 14;
    const popupWidth: number = 288;
    const flipX: boolean = px + gap + popupWidth > this.frameW && px - gap - popupWidth >= 0;
    const left: number = flipX ? px - gap - popupWidth : px + gap;
    const top: number = Math.min(Math.max(8, py - 40), Math.max(8, this.frameH - 260));
    return { x: left, y: top };
  }

  private saveLabel(): void {
    const point: SurveyPoint | null = this.selectedPoint();
    if (point === null) {
      this.editingLabel = false;
      return;
    }
    const cleaned: string | undefined = cleanPointLabel(this.labelDraft);
    const patch: SurveyPointPatch = { label: cleaned !== undefined ? cleaned : '' };
    AppStore.updatePoint(point.id, patch);
    this.editingLabel = false;
  }

  private saveAp(ap: AccessPoint): void {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null) {
      return;
    }
    const aps: AccessPoint[] = [];
    for (const existing of doc.accessPoints) {
      if (existing.id !== ap.id) {
        aps.push(existing);
        continue;
      }
      const updated: AccessPoint = {
        id: existing.id,
        x: existing.x,
        y: existing.y,
        name: this.apNameDraft.trim().substring(0, 60),
      };
      const note: string | undefined = cleanAccessPointNote(this.apNoteDraft);
      if (note !== undefined) {
        updated.note = note;
      }
      if (this.apIconDraft !== 'router') {
        updated.icon = this.apIconDraft as AccessPointIcon;
      }
      aps.push(updated);
    }
    AppStore.setAccessPoints(aps);
  }

  /** Move the dragged marker, keeping it inside the plan. */
  private dragAccessPoint(dx: number, dy: number): void {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null) {
      return;
    }
    const fit: number = this.fit();
    const scale: number = fit * this.zoom;
    const planW: number = doc.dimensions.width;
    const planH: number = doc.dimensions.height;
    for (const ap of doc.accessPoints) {
      if (ap.id !== this.dragApId) {
        continue;
      }
      ap.x = Math.min(planW, Math.max(0, Math.round(this.dragApFromX + dx / scale)));
      ap.y = Math.min(planH, Math.max(0, Math.round(this.dragApFromY + dy / scale)));
      this.apX = ap.x;
      this.apY = ap.y;
      this.redraw();
      return;
    }
  }

  /** Put the dragged marker's position into the survey. */
  private saveApPositions(): void {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null) {
      return;
    }
    const aps: AccessPoint[] = [];
    for (const ap of doc.accessPoints) {
      const copy: AccessPoint = { id: ap.id, x: ap.x, y: ap.y, name: ap.name };
      if (ap.note !== undefined) {
        copy.note = ap.note;
      }
      aps.push(copy);
    }
    AppStore.setAccessPoints(aps);
  }

  /** Commit the open access point's text after a pause in typing. */
  private scheduleApSave(ap: AccessPoint): void {
    if (this.apSaveTimer !== -1) {
      clearTimeout(this.apSaveTimer);
    }
    this.apSaveTimer = setTimeout((): void => {
      this.apSaveTimer = -1;
      this.saveAp(ap);
    }, 700);
  }

  private flushApSave(ap: AccessPoint): void {
    if (this.apSaveTimer !== -1) {
      clearTimeout(this.apSaveTimer);
      this.apSaveTimer = -1;
    }
    this.saveAp(ap);
  }

  @Builder
  private confirmBuilder() {
    ModalFrame({
      visible: this.confirmDeletePoint || this.confirmDeleteAp,
      title: this.confirmTitle(),
      onClose: () => {
        this.confirmDeletePoint = false;
        this.confirmDeleteAp = false;
      },
    }) {
      Column({ space: 16 }) {
        Text(this.confirmBody())
          .fontSize(TEXT_SM)
          .fontColor(palette().mutedForeground)
        Row({ space: 8 }) {
          Blank()
          AppButton({
            label: t('Cancel'),
            variant: 'outline',
            small: true,
            onTap: () => {
              this.confirmDeletePoint = false;
              this.confirmDeleteAp = false;
            },
          })
          AppButton({
            label: this.confirmDeletePoint ? t('Delete point') : t('Delete'),
            variant: 'destructive',
            small: true,
            onTap: () => {
              this.doDelete();
            },
          })
        }
        .width('100%')
      }
      .width('100%')
    }
  }

  private confirmTitle(): string {
    if (this.confirmDeletePoint) {
      const point: SurveyPoint | null = this.selectedPoint();
      return `Delete ${point !== null ? pointName(point.id, point.label) : 'this point'}?`;
    }
    return t('Delete this access point?');
  }

  private confirmBody(): string {
    if (this.confirmDeletePoint) {
      return t('The measurement is removed from this survey. This cannot be undone.');
    }
    return t('The marker is removed from the plan. This cannot be undone.');
  }

  private doDelete(): void {
    if (this.confirmDeletePoint) {
      const point: SurveyPoint | null = this.selectedPoint();
      if (point !== null) {
        AppStore.deletePoints([point.id]);
      }
      this.confirmDeletePoint = false;
      this.closeSelection();
      return;
    }
    const doc: SurveyDocument | null = this.doc();
    const ap: AccessPoint | null = this.selectedAp();
    if (doc !== null && ap !== null) {
      const aps: AccessPoint[] = [];
      for (const existing of doc.accessPoints) {
        if (existing.id !== ap.id) {
          aps.push(existing);
        }
      }
      AppStore.setAccessPoints(aps);
    }
    this.confirmDeleteAp = false;
    this.closeSelection();
  }

  /** Mock mode only: fill the plan with the synthetic points of the demo. */
  private addSamplePoints(): void {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null) {
      return;
    }
    const w: number = doc.dimensions.width;
    const h: number = doc.dimensions.height;
    const cols: number = 6;
    const rows: number = 4;
    const routerX: number = 0.28 * w;
    const routerY: number = 0.32 * h;
    const maxD: number = Math.sqrt(w * w + h * h) * 0.7;
    for (let r = 0; r < rows; r++) {
      for (let c = 0; c < cols; c++) {
        const x: number = Math.round(w * (0.1 + 0.8 * c / (cols - 1)));
        const y: number = Math.round(h * (0.12 + 0.76 * r / (rows - 1)));
        const d: number = Math.sqrt((x - routerX) * (x - routerX) + (y - routerY) * (y - routerY)) / maxD * 100;
        const strength: number = Math.round(Math.min(100, Math.max(12, 100 - d * 95 + ((r * 7 + c * 13) % 9) - 4)));
        const q: number = strength / 100;
        const wifi: WifiResults = {
          ssid: 'Demo Network',
          bssid: '9e05d696e830',
          rssi: Math.round(-100 + strength * 0.6),
          noise: -90 - ((r * 5 + c * 3) % 6),
          signalStrength: strength,
          channel: 44,
          security: 'WPA3 Personal',
          txRate: 960,
          phyMode: '11ax',
          channelWidth: 80,
          band: 5,
          currentSSID: true,
          strongestSSID: null,
        };
        AppStore.addPoint({
          x: x,
          y: y,
          wifiData: wifi,
          iperfData: {
            tcpDownload: {
              bitsPerSecond: Math.round(900e6 * q * q),
              retransmits: 0,
              jitterMs: null,
              lostPackets: null,
              packetsReceived: null,
              signalStrength: 0,
            },
            tcpUpload: {
              bitsPerSecond: Math.round(700e6 * q * q),
              retransmits: 0,
              jitterMs: null,
              lostPackets: null,
              packetsReceived: null,
              signalStrength: 0,
            },
            udpDownload: null,
            udpUpload: null,
          },
          timestamp: Date.now(),
          isEnabled: true,
        });
      }
    }
  }
}

interface Transform {
  scale: number;
  offsetX: number;
  offsetY: number;
}

function withAlphaString(hex: string, alpha: number): string {
  const a: number = Math.round(Math.max(0, Math.min(1, alpha)) * 255);
  const digits: string = a.toString(16).toUpperCase();
  return `#${digits.length === 1 ? '0' + digits : digits}${hex.substring(1)}`;
}

function mbpsOf(test: IperfTestProperty | null): string {
  if (test === null) {
    return '—';
  }
  return (test.bitsPerSecond / 1000000).toFixed(1);
}

function hasSpeed(point: SurveyPoint): boolean {
  return point.iperfData.tcpDownload !== null || point.iperfData.tcpUpload !== null ||
    point.iperfData.udpDownload !== null || point.iperfData.udpUpload !== null;
}
