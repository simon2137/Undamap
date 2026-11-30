/**
 * HeatmapRender.ets - one heat map image, exactly as the web app's WebGL +
 * 2D canvas pipeline produces it: the floor plan stretched to its natural
 * size, the inverse-distance-weighted heat layer over it, the reading
 * labels, the access point markers, the vertical legend and the caption.
 *
 * The per-pixel work is native (libheatmap.so, which reproduces the WebGL
 * pipeline including its premultiplied-alpha "white veil"); the vector and
 * text layers are drawn on an ArkUI Canvas, at the plan's pixel size - never
 * at the on-screen size.
 */
import { renderHeatmap } from 'libheatmap.so';
import { fileIo as fs } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { AccessPoint, Gradient, HeatmapScale, SurveyDocument } from '../model/Types';
import {
  HeatmapRange,
  heatmapValue,
  influenceRadius,
  parseHeatmapKey,
  resolveHeatmapRange,
  toDisplayRange,
} from '../model/HeatmapModel';
import { getColorAt, pointValueText, Rgba, rgbaToString } from './Gradient';
import { scanValue } from '../model/NearbyNetworks';
import { metricFormatter, percentageToRssi } from '../model/Format';
import { accessPointName, sanitizeFilename } from '../model/Schema';
import { SurveyStore } from '../store/SurveyStore';
import { getLogger } from '../common/Log';

const logger = getLogger('heatmap');

export interface HeatmapSpec {
  key: string;
  metric: string;
  property: string;
  title: string;
  /** a scanned map: the access points (BSSIDs) it takes the strongest of */
  include?: string[];
  /** a scanned map's caption is "Scanned signal: <title> (<unit>)" */
  scanned?: boolean;
}

export interface HeatmapGeometry {
  w: number;
  h: number;
  fontPx: number;
  legendBar: number;
  legendWidth: number;
  captionH: number;
  margin: number;
  outW: number;
  outH: number;
}

/** One measurement as the map uses it. */
export interface MapDatum {
  x: number;
  y: number;
  value: number;
  /** the point's Wi-Fi signal percent: the reading-label chip colour */
  signalStrength: number;
}

/** A prepared map: the plan+heat raster plus what the labels need. */
export interface MapRender {
  spec: HeatmapSpec;
  title: string;
  /** file path of the plan+heat PNG */
  basePath: string;
  /** the PNG bytes, for the download */
  png: Uint8Array | null;
  geometry: HeatmapGeometry;
  data: MapDatum[];
  range: HeatmapRange | null;
  count: number;
  error: string;
}

interface RasterResult {
  path: string;
  png: Uint8Array | null;
}

interface PlanRaster {
  pixels: ArrayBuffer;
  width: number;
  height: number;
}

/** Decoded floor plan pixels, cached per file and size. */
const planCache: Map<string, PlanRaster> = new Map<string, PlanRaster>();

export class HeatmapRender {
  /** The points that feed a map, in survey order (enabled, with a value). */
  static dataFor(doc: SurveyDocument, spec: HeatmapSpec): MapDatum[] {
    const include: string[] | undefined = spec.include;
    if (include !== undefined) {
      // a scanned map: the strongest signal of the access points it includes,
      // 0 for a point whose scan heard none of them (lib/Heatmaps.tsx dataFor)
      const scanned: MapDatum[] = [];
      for (const point of doc.surveyPoints) {
        if (!point.isEnabled) {
          continue;
        }
        const value: number | null = scanValue(point, include);
        if (value === null) {
          continue;
        }
        scanned.push({ x: point.x, y: point.y, value: value, signalStrength: value });
      }
      return scanned;
    }
    const parsed = parseHeatmapKey(spec.key);
    const out: MapDatum[] = [];
    for (const point of doc.surveyPoints) {
      if (!point.isEnabled) {
        continue;
      }
      const value: number | null = heatmapValue(point, parsed.metric, parsed.property);
      if (value === null) {
        continue;
      }
      out.push({
        x: point.x,
        y: point.y,
        value: value,
        signalStrength: point.wifiData.signalStrength,
      });
    }
    return out;
  }

  /** The automatic range of a map, in display units (for the scale control). */
  static automaticRange(doc: SurveyDocument, spec: HeatmapSpec): HeatmapRange {
    const data: MapDatum[] = HeatmapRender.dataFor(doc, spec);
    const values: number[] = [];
    for (const d of data) {
      values.push(d.value);
    }
    return toDisplayRange(spec.property, resolveHeatmapRange(spec.property, values, undefined));
  }

  /** The map's saved scale, or undefined when it has none. */
  static savedScale(doc: SurveyDocument, key: string): HeatmapScale | undefined {
    const ranges: Record<string, HeatmapScale> = doc.heatmapRanges;
    return Object.keys(ranges).indexOf(key) === -1 ? undefined : ranges[key];
  }

  /** Render one map's plan+heat raster and work out the composed size. */
  static async prepare(
    doc: SurveyDocument,
    spec: HeatmapSpec,
    asPercentage: boolean,
  ): Promise<MapRender> {
    const empty: MapRender = {
      spec: spec,
      title: spec.title,
      basePath: '',
      png: null,
      geometry: {
        w: 0, h: 0, fontPx: 0, legendBar: 0, legendWidth: 0, captionH: 0, margin: 0, outW: 0, outH: 0,
      },
      data: [],
      range: null,
      count: 0,
      error: '',
    };
    const w: number = doc.dimensions.width;
    const h: number = doc.dimensions.height;
    if (w <= 1 || h <= 1) {
      empty.error = 'Could not render this map.';
      return empty;
    }
    const data: MapDatum[] = HeatmapRender.dataFor(doc, spec);
    if (spec.include !== undefined && data.length === 0) {
      empty.error = 'None of the points in use has a scan.';
      return empty;
    }
    if (spec.metric !== 'signalStrength' && data.length === 0) {
      empty.error = spec.metric === 'snr'
        ? 'None of the points in use has a noise reading.'
        : 'None of the points in use has this measurement.';
      return empty;
    }
    const values: number[] = [];
    for (const d of data) {
      values.push(d.value);
    }
    const scale: HeatmapScale | undefined = HeatmapRender.savedScale(doc, spec.key);
    const range: HeatmapRange = resolveHeatmapRange(spec.property, values, scale);
    const span: number = range.max - range.min;
    if (!(span > 0) || !Number.isFinite(span)) {
      empty.error = 'Could not render this map.';
      return empty;
    }
    const geometry: HeatmapGeometry = HeatmapRender.geometry(doc, data, spec, asPercentage);
    const raster: RasterResult = await HeatmapRender.renderBase(doc, data, range, geometry, spec.key);
    return {
      spec: spec,
      title: spec.title,
      basePath: raster.path,
      png: raster.png,
      geometry: geometry,
      data: data,
      range: range,
      count: data.length,
      error: raster.path === '' ? 'Could not render this map.' : '',
    };
  }

  /** The sizes of the composed image (floor-plan pixels, no DPR). */
  static geometry(
    doc: SurveyDocument,
    data: MapDatum[],
    spec: HeatmapSpec,
    asPercentage: boolean,
  ): HeatmapGeometry {
    const w: number = doc.dimensions.width;
    const h: number = doc.dimensions.height;
    const fontPx: number = Math.max(13, Math.round(Math.min(w, h) * 0.022));
    const legendBar: number = Math.round(fontPx * 1.8);
    const legendWidth: number = legendBar + fontPx * 7;
    const captionH: number = Math.round(fontPx * 2.2);
    let margin: number = Math.round(fontPx * 1.2);
    if (doc.showPointValues) {
      const labelFont: number = Math.max(6, Math.round(fontPx * doc.pointValueScale / 100));
      const measure = new OffscreenCanvas(4, 4);
      const mctx = measure.getContext('2d');
      mctx.font = `600 ${labelFont}px sans-serif`;
      let widest: number = 0;
      for (const d of data) {
        widest = Math.max(widest,
          mctx.measureText(pointValueText(d.value, spec.metric, spec.property, asPercentage)).width);
      }
      const padX: number = Math.round(labelFont * 0.4);
      margin = Math.max(margin, Math.ceil(widest / 2 + padX + 2));
    }
    return {
      w: w,
      h: h,
      fontPx: fontPx,
      legendBar: legendBar,
      legendWidth: legendWidth,
      captionH: captionH,
      margin: margin,
      outW: w + margin * 2 + legendWidth,
      outH: h + margin * 2 + captionH,
    };
  }

  private static async renderBase(
    doc: SurveyDocument,
    data: MapDatum[],
    range: HeatmapRange,
    geometry: HeatmapGeometry,
    key: string,
  ): Promise<RasterResult> {
    const empty: RasterResult = { path: '', png: null };
    try {
      const plan: PlanRaster | null = await HeatmapRender.planPixels(doc, geometry.w, geometry.h);
      if (plan === null) {
        return empty;
      }
      const lut: Uint8Array = buildLut(doc.gradient);
      const triples: Float64Array = new Float64Array(data.length * 3);
      const span: number = range.max - range.min;
      for (let i = 0; i < data.length; i++) {
        triples[i * 3] = data[i].x;
        triples[i * 3 + 1] = data[i].y;
        triples[i * 3 + 2] = (data[i].value - range.min) / span;
      }
      let out = new ArrayBuffer(geometry.w * geometry.h * 4);
      const radius: number = influenceRadius(doc).radius;
      renderHeatmap(
        plan.pixels,
        out,
        geometry.w,
        geometry.h,
        triples,
        radius,
        doc.minOpacity,
        doc.maxOpacity,
        lut,
      );
      // The first call after a fresh buffer can come back empty on the
      // emulator; an empty raster means the tile would show a white map.
      if (!hasContent(out)) {
        logger.warn('The heat layer came back empty; rendering it again.');
        const retry = new ArrayBuffer(geometry.w * geometry.h * 4);
        renderHeatmap(
          plan.pixels,
          retry,
          geometry.w,
          geometry.h,
          triples,
          radius,
          doc.minOpacity,
          doc.maxOpacity,
          lut,
        );
        if (hasContent(retry)) {
          out = retry;
        } else {
          logger.warn('The heat layer is still empty; using the ArkTS renderer.');
          return await HeatmapRender.renderBaseCpu(doc, data, range, geometry, key);
        }
      }
      const options: image.InitializationOptions = {
        size: { width: geometry.w, height: geometry.h },
        pixelFormat: image.PixelMapFormat.RGBA_8888,
        alphaType: image.AlphaType.OPAQUE,
        editable: false,
      };
      const pixelMap: image.PixelMap = await image.createPixelMap(out, options);
      const packer = image.createImagePacker();
      const png: ArrayBuffer = await packer.packing(pixelMap, { format: 'image/png', quality: 100 });
      packer.release();
      pixelMap.release();
      const bytes = new Uint8Array(png);
      const path: string = `${SurveyStore.cacheDir()}/heatmap-${sanitizeFilename(key)}.png`;
      const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(file.fd, png);
      } finally {
        fs.closeSync(file);
      }
      return { path: path, png: bytes };
    } catch (e) {
      logger.error(`Rendering the heat layer failed: ${e instanceof Error ? e.message : String(e)}`);
      return empty;
    }
  }

  /**
   * The fallback renderer: the same picture computed in ArkTS at a reduced
   * resolution (the tile scales it up). Used when the native renderer cannot
   * be used on this device.
   */
  private static async renderBaseCpu(
    doc: SurveyDocument,
    data: MapDatum[],
    range: HeatmapRange,
    geometry: HeatmapGeometry,
    key: string,
  ): Promise<RasterResult> {
    const empty: RasterResult = { path: '', png: null };
    try {
      const plan: PlanRaster | null = await HeatmapRender.planPixels(doc, geometry.w, geometry.h);
      if (plan === null) {
        return empty;
      }
      const factor: number = Math.min(1, 480 / Math.max(geometry.w, geometry.h));
      const fw: number = Math.max(1, Math.round(geometry.w * factor));
      const fh: number = Math.max(1, Math.round(geometry.h * factor));
      const smallPlan = new Uint8Array(fw * fh * 4);
      const planBytes = new Uint8Array(plan.pixels);
      for (let y = 0; y < fh; y++) {
        const sy: number = Math.min(geometry.h - 1, Math.floor((y + 0.5) / factor));
        for (let x = 0; x < fw; x++) {
          const sx: number = Math.min(geometry.w - 1, Math.floor((x + 0.5) / factor));
          const from: number = (sy * geometry.w + sx) * 4;
          const to: number = (y * fw + x) * 4;
          smallPlan[to] = planBytes[from];
          smallPlan[to + 1] = planBytes[from + 1];
          smallPlan[to + 2] = planBytes[from + 2];
          smallPlan[to + 3] = planBytes[from + 3];
        }
      }
      const triples = new Float64Array(data.length * 3);
      const span: number = range.max - range.min;
      for (let i = 0; i < data.length; i++) {
        triples[i * 3] = data[i].x * factor;
        triples[i * 3 + 1] = data[i].y * factor;
        triples[i * 3 + 2] = (data[i].value - range.min) / span;
      }
      const small = new Uint8Array(fw * fh * 4);
      renderHeatmapCpu(
        smallPlan,
        small,
        fw,
        fh,
        triples,
        influenceRadius(doc).radius * factor,
        doc.minOpacity,
        doc.maxOpacity,
        buildLut(doc.gradient),
      );
      const options: image.InitializationOptions = {
        size: { width: fw, height: fh },
        pixelFormat: image.PixelMapFormat.RGBA_8888,
        alphaType: image.AlphaType.OPAQUE,
        editable: false,
      };
      const pixelMap: image.PixelMap = await image.createPixelMap(small.buffer as ArrayBuffer, options);
      const packer = image.createImagePacker();
      const png: ArrayBuffer = await packer.packing(pixelMap, { format: 'image/png', quality: 100 });
      packer.release();
      pixelMap.release();
      const path: string = `${SurveyStore.cacheDir()}/heatmap-${sanitizeFilename(key)}.png`;
      const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(file.fd, png);
      } finally {
        fs.closeSync(file);
      }
      logger.info('fallback raster ' + fw + 'x' + fh);
      return { path: path, png: new Uint8Array(png) };
    } catch (e) {
      logger.error(`The ArkTS heat renderer failed too: ${e instanceof Error ? e.message : String(e)}`);
      return empty;
    }
  }

  /** The floor plan decoded to W × H RGBA pixels. */
  private static async planPixels(
    doc: SurveyDocument,
    w: number,
    h: number,
  ): Promise<PlanRaster | null> {
    const path: string = SurveyStore.mediaPath(doc.floorplanImageName);
    const cacheKey: string = `${path}|${w}x${h}`;
    const cached: PlanRaster | undefined = planCache.get(cacheKey);
    if (cached !== undefined) {
      return cached;
    }
    try {
      const source = image.createImageSource(path);
      const options: image.DecodingOptions = {
        desiredSize: { width: w, height: h },
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888,
      };
      const pixelMap = await source.createPixelMap(options);
      const buffer = new ArrayBuffer(w * h * 4);
      await pixelMap.readPixelsToBuffer(buffer);
      pixelMap.release();
      source.release();
      const raster: PlanRaster = { pixels: buffer, width: w, height: h };
      planCache.set(cacheKey, raster);
      return raster;
    } catch (e) {
      logger.error(`Reading the floor plan failed: ${e instanceof Error ? e.message : String(e)}`);
      return null;
    }
  }

  /** Draw the whole image: white base, plan+heat, then the layers above. */
  static drawAll(
    ctx: CanvasRenderer,
    doc: SurveyDocument,
    item: MapRender,
    asPercentage: boolean,
    displayW: number,
    displayH: number,
  ): void {
    const geometry: HeatmapGeometry = item.geometry;
    if (displayW <= 0 || displayH <= 0) {
      return;
    }
    ctx.clearRect(0, 0, displayW, displayH);
    const scale: number = displayW / geometry.outW;
    ctx.save();
    if (scale !== 1) {
      ctx.scale(scale, scale);
    }
    ctx.strokeStyle = 'rgba(20,24,33,0.15)';
    ctx.lineWidth = 1;
    ctx.strokeRect(geometry.margin + 0.5, geometry.margin + 0.5, geometry.w - 1, geometry.h - 1);
    if (doc.showPointValues) {
      HeatmapRender.drawPointValues(ctx, doc, item, asPercentage, scale);
    }
    HeatmapRender.drawAccessPoints(ctx, doc.accessPoints, geometry, scale);
    if (item.range !== null) {
      HeatmapRender.drawLegend(ctx, doc.gradient, item.spec, item.range, geometry, asPercentage, scale);
    }
    HeatmapRender.drawCaption(ctx, doc, item.spec, item.count, geometry, asPercentage, scale);
    ctx.restore();
  }

  /**
   * A font size for the canvas, given a size in plan pixels.
   *
   * Two units stand between the plan and the screen, and the canvas only
   * converts one of them for us:
   *
   *  - the transform. `ctx.scale()` scales coordinates but never `ctx.font`,
   *    so a size meant for plan pixels has to be multiplied by `scale`
   *    (display width / planned width) by hand.
   *  - the density. Canvas coordinates are vp, but a size in `ctx.font` is in
   *    raw device pixels, so the same number is drawn at 1/density of the
   *    size the coordinates would give it. On a 2x screen that halves the
   *    type, which is exactly what "the percentages are tiny" looked like.
   *
   * Rounding matters too: the shorthand rejects a fractional size and falls
   * back to its default, which is smaller still.
   */
  private static fontPx(size: number, scale: number): string {
    const device: number = Math.round(size * scale * vp2px(1));
    return `${device > 1 ? device : 1}px`;
  }

  private static drawPointValues(
    ctx: CanvasRenderer,
    doc: SurveyDocument,
    item: MapRender,
    asPercentage: boolean,
    scale: number,
  ): void {
    const geometry: HeatmapGeometry = item.geometry;
    const font: number = Math.max(6, Math.round(geometry.fontPx * doc.pointValueScale / 100));
    const padX: number = Math.round(font * 0.4);
    const padY: number = Math.round(font * 0.2);
    ctx.font = `600 ${HeatmapRender.fontPx(font, scale)} sans-serif`;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    for (const d of item.data) {
      const text: string = pointValueText(d.value, item.spec.metric, item.spec.property, asPercentage);
      const width: number = ctx.measureText(text).width + padX * 2;
      const height: number = font + padY * 2;
      const cx: number = geometry.margin + d.x;
      const cy: number = geometry.margin + d.y;
      const colour: Rgba = getColorAt(d.signalStrength / 100, doc.gradient);
      ctx.fillStyle = rgbaToString(colour.r, colour.g, colour.b, doc.pointValueOpacity);
      ctx.beginPath();
      ctx.roundRect(cx - width / 2, cy - height / 2, width, height, height / 2);
      ctx.fill();
      ctx.fillStyle = doc.pointValueColor;
      ctx.fillText(text, cx, cy);
    }
  }

  private static drawAccessPoints(
    ctx: CanvasRenderer,
    accessPoints: AccessPoint[],
    geometry: HeatmapGeometry,
    scale: number,
  ): void {
    const size: number = geometry.fontPx * 1.7;
    const half: number = size / 2;
    const font: number = Math.round(geometry.fontPx * 0.8);
    for (const ap of accessPoints) {
      const x: number = geometry.margin + ap.x;
      const y: number = geometry.margin + ap.y;
      ctx.beginPath();
      ctx.roundRect(x - half, y - half, size, size, size * 0.24);
      ctx.fillStyle = '#14181f';
      ctx.fill();
      ctx.lineWidth = size * 0.08;
      ctx.strokeStyle = '#ffffff';
      ctx.stroke();
      const icon: number = size * 0.72;
      const k: number = icon / 24;
      ctx.save();
      ctx.translate(x - icon / 2, y - icon / 2 - k);
      ctx.scale(k, k);
      ctx.strokeStyle = '#ffffff';
      ctx.lineWidth = 2;
      ctx.lineCap = 'round';
      ctx.lineJoin = 'round';
      ctx.beginPath();
      ctx.roundRect(2, 14, 20, 8, 2);
      ctx.stroke();
      const paths: string[] = [
        'M6.01 18H6',
        'M10.01 18H10',
        'M15 10v4',
        'M17.84 7.17a4 4 0 0 0-5.66 0',
        'M20.66 4.34a8 8 0 0 0-11.31 0',
      ];
      for (const commands of paths) {
        ctx.stroke(new Path2D(commands));
      }
      ctx.restore();
      const label: string = accessPointName(ap);
      const pad: number = font * 0.3;
      ctx.font = `600 ${HeatmapRender.fontPx(font, scale)} sans-serif`;
      ctx.textAlign = 'center';
      ctx.textBaseline = 'top';
      const chipWidth: number = ctx.measureText(label).width + pad * 2;
      const chipHeight: number = font * 1.25 + pad * 2;
      const top: number = y + half + size * 0.25;
      ctx.fillStyle = 'rgba(20, 24, 33, 0.85)';
      ctx.beginPath();
      ctx.roundRect(x - chipWidth / 2, top, chipWidth, chipHeight, pad);
      ctx.fill();
      ctx.fillStyle = '#ffffff';
      ctx.fillText(label, x, top + pad);
    }
  }

  private static drawLegend(
    ctx: CanvasRenderer,
    gradient: Gradient,
    spec: HeatmapSpec,
    range: HeatmapRange,
    geometry: HeatmapGeometry,
    asPercentage: boolean,
    scale: number,
  ): void {
    const x: number = geometry.margin + geometry.w + geometry.margin;
    const y: number = geometry.margin;
    const barWidth: number = geometry.legendBar;
    const height: number = geometry.h;
    const fontPx: number = geometry.fontPx;
    for (let i = 0; i < height; i++) {
      const normalized: number = (height - i) / height;
      const colour: Rgba = getColorAt(normalized, gradient);
      ctx.fillStyle = rgbaToString(colour.r, colour.g, colour.b, 1);
      ctx.fillRect(x, y + i, barWidth, 1);
    }
    ctx.strokeStyle = 'rgba(20,24,33,0.25)';
    ctx.lineWidth = 1;
    ctx.strokeRect(x + 0.5, y + 0.5, barWidth - 1, height - 1);

    const ticks: number = 5;
    ctx.fillStyle = '#14181f';
    ctx.font = `${HeatmapRender.fontPx(fontPx, scale)} sans-serif`;
    ctx.textAlign = 'left';
    ctx.textBaseline = 'middle';
    for (let i = 0; i <= ticks; i++) {
      const ty: number = y + (height * i) / ticks;
      const value: number = range.max - ((range.max - range.min) * i) / ticks;
      ctx.beginPath();
      ctx.moveTo(x + barWidth, ty);
      ctx.lineTo(x + barWidth + fontPx * 0.5, ty);
      ctx.strokeStyle = 'rgba(20,24,33,0.6)';
      ctx.stroke();
      const shown: number = (spec.metric === 'signalStrength' && !asPercentage)
        ? percentageToRssi(value) : value;
      ctx.fillText(metricFormatter(shown, spec.metric, spec.property, asPercentage),
        x + barWidth + fontPx * 0.8, ty);
    }
  }

  private static drawCaption(
    ctx: CanvasRenderer,
    doc: SurveyDocument,
    spec: HeatmapSpec,
    count: number,
    geometry: HeatmapGeometry,
    asPercentage: boolean,
    scale: number,
  ): void {
    const fontPx: number = geometry.fontPx;
    const captionY: number = geometry.margin + geometry.h + geometry.captionH / 2 + geometry.margin / 2;
    let title: string = spec.title;
    if (spec.include !== undefined) {
      title = `Scanned signal: ${spec.title} (${asPercentage ? '%' : 'dBm'})`;
    } else if (spec.metric === 'signalStrength') {
      title = asPercentage ? 'Signal strength (%)' : 'Signal strength (dBm)';
    } else if (spec.property === 'snr') {
      title = 'Signal-to-noise ratio (dB)';
    }
    ctx.textAlign = 'left';
    ctx.textBaseline = 'middle';
    ctx.fillStyle = '#14181f';
    ctx.font = `600 ${HeatmapRender.fontPx(fontPx, scale)} sans-serif`;
    ctx.fillText(title, geometry.margin, captionY);

    let when: string = '';
    if (count > 0) {
      let latest: number = 0;
      for (const p of doc.surveyPoints) {
        latest = Math.max(latest, p.timestamp);
      }
      when = new Date(latest).toLocaleDateString();
    }
    const right: string = `${doc.floorplanImageName}   ${count} point${count === 1 ? '' : 's'}   ${when}`;
    ctx.textAlign = 'right';
    ctx.fillStyle = '#6b7280';
    ctx.font = `${HeatmapRender.fontPx(fontPx * 0.85, scale)} sans-serif`;
    ctx.fillText(right, geometry.margin + geometry.w, captionY);
  }
}


/**
 * The same heat layer computed in ArkTS, at a reduced resolution. It is the
 * safety net for devices where the native renderer cannot be used (and for
 * the occasional call that comes back empty on an emulator); the result is
 * scaled up by the Image that shows it.
 */
function renderHeatmapCpu(
  plan: Uint8Array,
  out: Uint8Array,
  width: number,
  height: number,
  triples: Float64Array,
  radius: number,
  minOpacity: number,
  maxOpacity: number,
  lut: Uint8Array,
): void {
  const radiusSq: number = radius * radius;
  for (let py = 0; py < height; py++) {
    const y: number = py + 0.5;
    for (let px = 0; px < width; px++) {
      const x: number = px + 0.5;
      let weightedSum: number = 0;
      let weightTotal: number = 0;
      for (let i = 0; i < triples.length; i += 3) {
        const dx: number = x - triples[i];
        const dy: number = y - triples[i + 1];
        const distSq: number = dx * dx + dy * dy;
        if (distSq < 1e-6) {
          weightedSum = triples[i + 2];
          weightTotal = 1;
          break;
        }
        if (distSq > radiusSq) {
          continue;
        }
        const weight: number = 1 / Math.pow(distSq, 1.5);
        weightedSum += weight * triples[i + 2];
        weightTotal += weight;
      }
      const idx: number = (py * width + px) * 4;
      const bgAlpha: number = plan[idx + 3] / 255;
      const bgR: number = Math.round(plan[idx] * bgAlpha);
      const bgG: number = Math.round(plan[idx + 1] * bgAlpha);
      const bgB: number = Math.round(plan[idx + 2] * bgAlpha);
      if (weightTotal === 0) {
        const veil: number = 255 * (1 - bgAlpha);
        out[idx] = Math.min(255, Math.round(bgB + veil));
        out[idx + 1] = Math.min(255, Math.round(bgG + veil));
        out[idx + 2] = Math.min(255, Math.round(bgR + veil));
        out[idx + 3] = 255;
        continue;
      }
      let signal: number = weightedSum / weightTotal;
      signal = Math.min(1, Math.max(0, signal));
      let tt: number = 256 * signal - 0.5;
      tt = Math.min(255, Math.max(0, tt));
      const i0: number = Math.floor(tt);
      const f: number = tt - i0;
      const i1: number = Math.min(i0 + 1, 255);
      const cr: number = lut[i0 * 4] * (1 - f) + lut[i1 * 4] * f;
      const cg: number = lut[i0 * 4 + 1] * (1 - f) + lut[i1 * 4 + 1] * f;
      const cb: number = lut[i0 * 4 + 2] * (1 - f) + lut[i1 * 4 + 2] * f;
      const alpha: number = minOpacity + (maxOpacity - minOpacity) * signal;
      const r1: number = Math.min(255, Math.round(cr * alpha + bgR * (1 - alpha)));
      const g1: number = Math.min(255, Math.round(cg * alpha + bgG * (1 - alpha)));
      const b1: number = Math.min(255, Math.round(cb * alpha + bgB * (1 - alpha)));
      const a1: number = Math.min(255, Math.round(alpha * alpha * 255 + (bgAlpha * 255) * (1 - alpha)));
      const white: number = 255 * (1 - a1 / 255);
      out[idx] = Math.min(255, Math.round(b1 + white));
      out[idx + 1] = Math.min(255, Math.round(g1 + white));
      out[idx + 2] = Math.min(255, Math.round(r1 + white));
      out[idx + 3] = 255;
    }
  }
}

/** Does the raster contain anything but the white background? */
function hasContent(pixels: ArrayBuffer): boolean {
  const view = new Uint8Array(pixels);
  let nonWhite = 0;
  for (let i = 0; i < view.length; i += 4000) {
    if (view[i] < 250 || view[i + 1] < 250 || view[i + 2] < 250) {
      nonWhite++;
      if (nonWhite > 20) {
        return true;
      }
    }
  }
  return false;
}

/** 256 colour samples of the gradient, as the WebGL LUT texture. */
export function buildLut(gradient: Gradient): Uint8Array {
  const lut = new Uint8Array(256 * 4);
  for (let i = 0; i < 256; i++) {
    const colour: Rgba = getColorAt(i / 255, gradient);
    lut[i * 4 + 0] = Math.round(colour.r);
    lut[i * 4 + 1] = Math.round(colour.g);
    lut[i * 4 + 2] = Math.round(colour.b);
    lut[i * 4 + 3] = Math.round(colour.a * 255);
  }
  return lut;
}
