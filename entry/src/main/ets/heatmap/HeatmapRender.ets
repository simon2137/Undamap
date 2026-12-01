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

/**
 * A counter per map, so every render gets a file name of its own.
 *
 * ArkUI's `Image` caches a decoded bitmap by URI: overwriting one fixed file
 * left the tile showing the previous render - the slider moved, the number
 * under it changed, the picture did not. Alternating between two names only
 * helped every other render, because the name it came back to had been
 * decoded already. A fresh name every time means the Image has never seen the
 * URI; the previous file is removed once the new one is on disk.
 */
const rasterSeq: Map<string, number> = new Map<string, number>();

export class HeatmapRender {
  /** The next raster file name for a map; see `rasterSeq`. */
  private static rasterPath(key: string): string {
    const name: string = sanitizeFilename(key);
    const next: number = (rasterSeq.get(name) ?? 0) + 1;
    rasterSeq.set(name, next);
    const dir: string = SurveyStore.cacheDir();
    // Two renders back, never the one before: that file may still be the one
    // the Image is showing, and unlinking it mid-decode is what produced a
    // half-drawn map (white above, heat only along the bottom).
    if (next > 2) {
      try {
        fs.unlinkSync(`${dir}/heatmap-${name}-${next - 2}.png`);
      } catch (e) {
        // already gone: harmless
      }
    }
    return `${dir}/heatmap-${name}-${next}.png`;
  }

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

  /**
   * Render one map's plan+heat raster and work out the composed size.
   *
   * `quality` is the raster's resolution relative to the plan: 1 for the
   * finished map, less while a slider is being dragged so that the picture
   * can follow the finger. The tile stretches the result back to the plan
   * size, so only sharpness changes.
   */
  static async prepare(
    doc: SurveyDocument,
    spec: HeatmapSpec,
    asPercentage: boolean,
    quality: number = 1,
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
    const raster: RasterResult = await HeatmapRender.renderBase(doc, data, range, geometry, spec.key, quality);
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
    scale: number,
  ): Promise<RasterResult> {
    const empty: RasterResult = { path: '', png: null };
    try {
      const t0: number = Date.now();
      // The raster is rendered at `scale` times the plan size: 1 for the
      // finished map, less while a slider is being dragged, so the picture can
      // follow the finger. The tile stretches whatever comes out to the plan
      // size, so a smaller raster only costs sharpness, never layout.
      const rw: number = Math.max(1, Math.round(geometry.w * scale));
      const rh: number = Math.max(1, Math.round(geometry.h * scale));
      const plan: PlanRaster | null = await HeatmapRender.planPixels(doc, rw, rh);
      if (plan === null) {
        return empty;
      }
      const t1: number = Date.now();
      const lut: Uint8Array = buildLut(doc.gradient);
      const triples: Float64Array = new Float64Array(data.length * 3);
      const span: number = range.max - range.min;
      for (let i = 0; i < data.length; i++) {
        triples[i * 3] = data[i].x * scale;
        triples[i * 3 + 1] = data[i].y * scale;
        triples[i * 3 + 2] = (data[i].value - range.min) / span;
      }
      let out = new ArrayBuffer(rw * rh * 4);
      const radius: number = influenceRadius(doc).radius * scale;
      renderHeatmap(
        plan.pixels,
        out,
        rw,
        rh,
        triples,
        radius,
        doc.minOpacity,
        doc.maxOpacity,
        lut,
      );
      // The native renderer occasionally returns an empty raster on the x86
      // emulator, and always at a large radius - the one case where it is also
      // the slowest. Retrying it doubled the wait for the same blank picture,
      // so a single empty result goes straight to the ArkTS renderer instead.
      if (!hasContent(out)) {
        logger.warn(`The heat layer came back empty (r=${Math.round(radius)} ${rw}x${rh}); using the ArkTS renderer.`);
        return await HeatmapRender.renderBaseCpu(doc, data, range, geometry, key, scale);
      }
      const options: image.InitializationOptions = {
        size: { width: rw, height: rh },
        pixelFormat: image.PixelMapFormat.RGBA_8888,
        alphaType: image.AlphaType.OPAQUE,
        editable: false,
      };
      const t2: number = Date.now();
      const pixelMap: image.PixelMap = await image.createPixelMap(out, options);
      const t3: number = Date.now();
      // Every render is written to a file whose name alternates between two
      // per map (`rasterPath`), so the Image always gets a URI it has not
      // decoded before. Handing it a PixelMap during a drag instead looked
      // cheaper, but switching the Image's source between a PixelMap and a
      // path does not reliably rebuild the node - the map then kept showing
      // the picture from before the drag, whatever the radius said.
      const packer = image.createImagePacker();
      const png: ArrayBuffer = await packer.packing(pixelMap, { format: 'image/png', quality: 100 });
      packer.release();
      pixelMap.release();
      const t4: number = Date.now();
      const bytes = new Uint8Array(png);
      const path: string = HeatmapRender.rasterPath(key);
      const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(file.fd, png);
      } finally {
        fs.closeSync(file);
      }
      const t5: number = Date.now();
      logger.debug(`timing r=${Math.round(radius)} ${rw}x${rh}${scale < 1 ? ' preview' : ''} plan=${t1 - t0} heat=${t2 - t1} pm=${t3 - t2} png=${t4 - t3} write=${t5 - t4} total=${t5 - t0}`);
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
    scale: number,
  ): Promise<RasterResult> {
    const empty: RasterResult = { path: '', png: null };
    try {
      const plan: PlanRaster | null = await HeatmapRender.planPixels(doc, geometry.w, geometry.h);
      if (plan === null) {
        return empty;
      }
      const factor: number = Math.min(1, 768 / Math.max(geometry.w, geometry.h)) * scale;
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
      const path: string = HeatmapRender.rasterPath(key);
      const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(file.fd, png);
      } finally {
        fs.closeSync(file);
      }
      logger.debug('fallback raster ' + fw + 'x' + fh);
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

  /**
   * Draw the whole image: white base, plan+heat, then the layers above.
   *
   * `clear` is false when the caller has already cleared and transformed the
   * canvas — the enlarged view draws the same image at zoom and pan, so it
   * clears the whole frame itself and then hands the transform down here.
   */
  static drawAll(
    ctx: CanvasRenderer,
    doc: SurveyDocument,
    item: MapRender,
    asPercentage: boolean,
    displayW: number,
    displayH: number,
    clear: boolean = true,
  ): void {
    const geometry: HeatmapGeometry = item.geometry;
    if (displayW <= 0 || displayH <= 0) {
      return;
    }
    if (clear) {
      ctx.clearRect(0, 0, displayW, displayH);
    }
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

/**
 * Does the raster contain anything but the white background?
 *
 * The step is proportional to the buffer rather than fixed, and the threshold
 * with it: a preview raster at a small radius can hold the heat in a handful
 * of pixels, and a fixed step of 4000 bytes over a 512×382 buffer only looks
 * at 195 pixels - few enough to miss the heat and re-render the map three
 * times for nothing.
 */
function hasContent(pixels: ArrayBuffer): boolean {
  const view = new Uint8Array(pixels);
  const samples: number = 4000;
  const step: number = Math.max(4, Math.floor(view.length / samples / 4) * 4);
  let nonWhite = 0;
  for (let i = 0; i < view.length; i += step) {
    if (view[i] < 250 || view[i + 1] < 250 || view[i + 2] < 250) {
      nonWhite++;
    }
  }
  return nonWhite > 1;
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
