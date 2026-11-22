/**
 * Theme.ets - the design tokens of the web app (src/app/globals.css) as
 * concrete colours, for the light and the dark theme.
 *
 * "The heat maps are loud, so the interface stays quiet: cool greys,
 * graphite text, one violet accent for the things you can act on."
 */

export class Palette {
  background: string = '#F6F7F8';
  foreground: string = '#181C25';
  surface: string = '#FFFFFF';
  surfaceForeground: string = '#181C25';
  card: string = '#FFFFFF';
  cardForeground: string = '#181C25';
  popover: string = '#FFFFFF';
  popoverForeground: string = '#181C25';
  primary: string = '#1D212B';
  primaryForeground: string = '#FFFFFF';
  secondary: string = '#EBECF0';
  secondaryForeground: string = '#1D212B';
  muted: string = '#EEEFF2';
  mutedForeground: string = '#535965';
  accent: string = '#EBECF0';
  accentForeground: string = '#1D212B';
  brand: string = '#6D54CF';
  brandForeground: string = '#FFFFFF';
  brandSoft: string = '#EEEBFA';
  destructive: string = '#DC2828';
  destructiveForeground: string = '#FFFFFF';
  success: string = '#25935F';
  warning: string = '#DC8F09';
  border: string = '#DCDFE4';
  input: string = '#D1D4DC';
  ring: string = '#6D54CF';
  plate: string = '#FCFCFD';
  plateDot: string = '#CBCFD7';
  isDark: boolean = false;
}

export function lightPalette(): Palette {
  const p: Palette = new Palette();
  return p;
}

export function darkPalette(): Palette {
  const p: Palette = new Palette();
  p.background = '#13151B';
  p.foreground = '#E8EAED';
  p.surface = '#1A1D23';
  p.surfaceForeground = '#E8EAED';
  p.card = '#1A1D23';
  p.cardForeground = '#E8EAED';
  p.popover = '#1D1F26';
  p.popoverForeground = '#E8EAED';
  p.primary = '#E8EAED';
  p.primaryForeground = '#15181E';
  p.secondary = '#282C33';
  p.secondaryForeground = '#E8EAED';
  p.muted = '#262931';
  p.mutedForeground = '#ABB0BA';
  p.accent = '#2B2E36';
  p.accentForeground = '#E8EAED';
  p.brand = '#9A86EA';
  p.brandForeground = '#15181E';
  p.brandSoft = '#2A2442';
  p.destructive = '#D34545';
  p.destructiveForeground = '#FFFFFF';
  p.success = '#3DB87E';
  p.warning = '#F4AE34';
  p.border = '#32363E';
  p.input = '#3C4049';
  p.ring = '#9A86EA';
  p.plate = '#181A20';
  p.plateDot = '#373B43';
  p.isDark = true;
  return p;
}

export function paletteFor(dark: boolean): Palette {
  return dark ? darkPalette() : lightPalette();
}

/** The radius scale of the design (--radius: 0.5rem). */
export const RADIUS: number = 8;
export const RADIUS_MD: number = 6;
export const RADIUS_SM: number = 4;

/** Font stack of the web app: the platform's own UI sans. */
export const FONT_FAMILY: string = 'HarmonyOS Sans';

/** "#RRGGBB" + alpha -> "#AARRGGBB", the 8-digit form ArkUI takes. */
export function withAlpha(hex: string, alpha: number): string {
  const a: number = Math.round(Math.max(0, Math.min(1, alpha)) * 255);
  const digits: string = a.toString(16).toUpperCase();
  const padded: string = digits.length === 1 ? `0${digits}` : digits;
  return `#${padded}${hex.substring(1)}`;
}

/** The access point chip colours: a muted tint of the point's hue. */
export function apChipBackground(hue: number, dark: boolean): string {
  return dark ? hsl(hue, 18, 20) : hsl(hue, 32, 92);
}

export function apChipForeground(hue: number, dark: boolean): string {
  return dark ? hsl(hue, 30, 78) : hsl(hue, 30, 30);
}

export function apChipBorder(hue: number, dark: boolean): string {
  return dark ? hsl(hue, 16, 30) : hsl(hue, 25, 82);
}

/** hsl(h, s%, l%) as "#RRGGBB". */
export function hsl(h: number, s: number, l: number): string {
  const hh: number = h / 360;
  const ss: number = s / 100;
  const ll: number = l / 100;
  let r: number = ll;
  let g: number = ll;
  let b: number = ll;
  if (ss !== 0) {
    const q: number = ll < 0.5 ? ll * (1 + ss) : ll + ss - ll * ss;
    const p: number = 2 * ll - q;
    r = hueToRgb(p, q, hh + 1 / 3);
    g = hueToRgb(p, q, hh);
    b = hueToRgb(p, q, hh - 1 / 3);
  }
  return `#${byte(r)}${byte(g)}${byte(b)}`;
}

function hueToRgb(p: number, q: number, t: number): number {
  let tt: number = t;
  if (tt < 0) {
    tt += 1;
  }
  if (tt > 1) {
    tt -= 1;
  }
  if (tt < 1 / 6) {
    return p + (q - p) * 6 * tt;
  }
  if (tt < 1 / 2) {
    return q;
  }
  if (tt < 2 / 3) {
    return p + (q - p) * (2 / 3 - tt) * 6;
  }
  return p;
}

function byte(value: number): string {
  const n: number = Math.round(Math.max(0, Math.min(1, value)) * 255);
  const hex: string = n.toString(16).toUpperCase();
  return hex.length === 1 ? `0${hex}` : hex;
}
