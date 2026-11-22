/**
 * Gradient.ets - the colour gradient of the heat map: its stops, the
 * interpolation between them, and the text of a reading label. Ported from
 * src/lib/utils-gradient.ts and src/lib/heatmap-label.ts.
 */
import { Gradient } from '../model/Types';
import { metricFormatter, percentageToRssi } from '../model/Format';

export interface Rgba {
  r: number;
  g: number;
  b: number;
  a: number;
}

/** A stop of the gradient, with the colour string as stored. */
export interface GradientStop {
  position: number;
  color: string;
}

/** "rgba(255, 0, 0, 0.6)" -> {r, g, b, a}; invalid input is black. */
export function rgbaStringToObject(rgba: string): Rgba {
  const match = /rgba?\((\d+),\s*(\d+),\s*(\d+),?\s*([\d.]+)?\)/.exec(rgba);
  if (match === null) {
    return { r: 0, g: 0, b: 0, a: 1 };
  }
  return {
    r: parseInt(match[1], 10),
    g: parseInt(match[2], 10),
    b: parseInt(match[3], 10),
    a: match[4] !== undefined ? parseFloat(match[4]) : 1,
  };
}

export function rgbaToString(r: number, g: number, b: number, a: number): string {
  return `rgba(${r}, ${g}, ${b}, ${a.toFixed(2)})`;
}

export function interpolateColor(color1: Rgba, color2: Rgba, factor: number): Rgba {
  return {
    r: Math.round(color1.r + (color2.r - color1.r) * factor),
    g: Math.round(color1.g + (color2.g - color1.g) * factor),
    b: Math.round(color1.b + (color2.b - color1.b) * factor),
    a: color1.a + (color2.a - color1.a) * factor,
  };
}

/** The gradient as stops sorted by position. */
export function sortedStops(gradient: Gradient): GradientStop[] {
  const stops: GradientStop[] = [];
  for (const key of Object.keys(gradient)) {
    const position: number = Number(key);
    if (Number.isFinite(position)) {
      stops.push({ position: position, color: gradient[key] });
    }
  }
  stops.sort((a: GradientStop, b: GradientStop): number => a.position - b.position);
  return stops;
}

/** The interpolated colour for a value in 0..1 from a gradient. */
export function getColorAt(value: number, gradient: Gradient): Rgba {
  const stops: GradientStop[] = sortedStops(gradient);
  if (stops.length === 0) {
    return { r: 0, g: 0, b: 0, a: 1 };
  }
  const clamped: number = Math.min(1.0, Math.max(0.0, value));
  if (clamped <= stops[0].position) {
    return rgbaStringToObject(stops[0].color);
  }
  const last: GradientStop = stops[stops.length - 1];
  if (clamped >= last.position) {
    return rgbaStringToObject(last.color);
  }
  for (let i = 0; i < stops.length - 1; i++) {
    const lower: GradientStop = stops[i];
    const upper: GradientStop = stops[i + 1];
    if (clamped >= lower.position && clamped <= upper.position) {
      const factor: number = (clamped - lower.position) / (upper.position - lower.position);
      return interpolateColor(
        rgbaStringToObject(lower.color),
        rgbaStringToObject(upper.color),
        factor,
      );
    }
  }
  return rgbaStringToObject(last.color);
}

/** "#rrggbb" of an rgba string. */
export function rgbaToHex(rgba: string): string {
  const parts: string[] = rgba.match(/[\d.]+/g) ?? [];
  if (parts.length < 3) {
    return '#000000';
  }
  const r: number = parseInt(parts[0]);
  const g: number = parseInt(parts[1]);
  const b: number = parseInt(parts[2]);
  return `#${((1 << 24) + (r << 16) + (g << 8) + b).toString(16).substring(1)}`;
}

export function hexToRgbaString(hex: string, alpha: number): string {
  const r: number = parseInt(hex.substring(1, 3), 16);
  const g: number = parseInt(hex.substring(3, 5), 16);
  const b: number = parseInt(hex.substring(5, 7), 16);
  return `rgba(${r}, ${g}, ${b}, ${alpha})`;
}

/** The text of a reading label: the value in its natural units. */
export function pointValueText(
  value: number,
  metric: string,
  property: string,
  asPercentage: boolean,
): string {
  const shown: number = (metric === 'signalStrength' && !asPercentage)
    ? percentageToRssi(value)
    : value;
  return metricFormatter(shown, metric, property, asPercentage);
}
