/**
 * LucideIcons.ets - the access point markers' icons, drawn as canvas
 * commands on the 24 x 24 grid lucide draws them on.
 *
 * Why not Path2D: ArkUI's `Path2D` does NOT take the canvas transform.
 * `ctx.translate()` and `ctx.scale()` have no effect on a path stroked from
 * `new Path2D(d)` - it is rasterised at the numbers written in `d`, in
 * canvas pixels, at the origin of the untransformed canvas. Measured on the
 * 2in1 emulator (3120 x 2080, density 1.9): a router icon stroked under
 * `scale(k, k)` with k = 1.33 came out 18 px across at the top-left of its
 * 44 px badge, and doubling k to 2.66 left it 18 px - while a 24-unit square
 * drawn with moveTo/lineTo inside the very same transform came out the
 * expected 32 px. Hence the icons below are issued as native commands, which
 * do follow the transform, exactly as the web app's Path2D strokes do.
 *
 * Each function draws in the 24-unit grid, so the caller only has to
 * translate to the icon's top-left and scale by (icon size / 24). The
 * stroke style, width and caps are the caller's too: 2 units, white, round.
 */
import { AccessPointIcon } from '../model/Types';

/** The router icon: lucide "router" 1.63.0 (ISC). */
function strokeRouter(ctx: CanvasRenderer): void {
  // the body, a rounded rectangle
  ctx.beginPath();
  ctx.roundRect(2, 14, 20, 8, 2);
  ctx.stroke();
  // its two indicator lights, zero-length lines with a round cap
  ctx.beginPath();
  ctx.moveTo(6.01, 18);
  ctx.lineTo(6, 18);
  ctx.stroke();
  ctx.beginPath();
  ctx.moveTo(10.01, 18);
  ctx.lineTo(10, 18);
  ctx.stroke();
  // the antenna stem
  ctx.beginPath();
  ctx.moveTo(15, 10);
  ctx.lineTo(15, 14);
  ctx.stroke();
  // two signal arcs, both centred on (15.01, 9.997) and sweeping anticlockwise
  ctx.beginPath();
  ctx.moveTo(17.84, 7.17);
  ctx.arc(15.01, 9.997, 4, -0.7848, -2.3568, true);
  ctx.stroke();
  ctx.beginPath();
  ctx.moveTo(20.66, 4.34);
  ctx.arc(15.005, 9.999, 8, -0.7857, -2.3559, true);
  ctx.stroke();
}

/** The wifi icon: lucide "wifi" 1.63.0 (ISC). */
function strokeWifi(ctx: CanvasRenderer): void {
  // the dot at the bottom, and three arcs above it sharing a centre at
  // (12, 20) - which is where lucide's arc flags put them
  ctx.beginPath();
  ctx.moveTo(12, 20);
  ctx.lineTo(12.01, 20);
  ctx.stroke();
  ctx.beginPath();
  ctx.moveTo(2, 8.82);
  ctx.arc(12, 20, 15, -2.3005, -0.8411, false);
  ctx.stroke();
  ctx.beginPath();
  ctx.moveTo(5, 12.859);
  ctx.arc(12, 20, 10, -2.3462, -0.7954, false);
  ctx.stroke();
  ctx.beginPath();
  ctx.moveTo(8.5, 16.429);
  ctx.arc(12, 20, 5, -2.3462, -0.7954, false);
  ctx.stroke();
}

/** The outdoor icon: lucide "radio-tower" 1.63.0 (ISC). */
function strokeTower(ctx: CanvasRenderer): void {
  // the left wave, a cubic curve
  ctx.beginPath();
  ctx.moveTo(4.9, 16.1);
  ctx.bezierCurveTo(1, 12.2, 1, 5.8, 4.9, 1.9);
  ctx.stroke();
  // its inner arc
  ctx.beginPath();
  ctx.moveTo(7.8, 4.7);
  ctx.arc(12.218, 8.964, 6.14, -2.3739, -3.6967, true);
  ctx.stroke();
  // the head
  ctx.beginPath();
  ctx.moveTo(14, 9);
  ctx.arc(12, 9, 2, 0, Math.PI * 2, false);
  ctx.stroke();
  // the right wave and its inner arc
  ctx.beginPath();
  ctx.moveTo(16.2, 4.8);
  ctx.bezierCurveTo(18.2, 6.8, 18.46, 9.91, 17, 12.27);
  ctx.stroke();
  ctx.beginPath();
  ctx.moveTo(19.1, 1.9);
  ctx.arc(12.064, 8.95, 9.96, -0.7864, 0.7864, false);
  ctx.stroke();
  // the legs
  ctx.beginPath();
  ctx.moveTo(9.5, 18);
  ctx.lineTo(14.5, 18);
  ctx.stroke();
  ctx.beginPath();
  ctx.moveTo(8, 22);
  ctx.lineTo(12, 11);
  ctx.lineTo(16, 22);
  ctx.stroke();
}

/**
 * Draw one marker's icon in the current transform, on the 24-unit grid:
 * "router" when it names none, the way the web app defaults.
 */
export function strokeAccessPointIcon(ctx: CanvasRenderer, icon: AccessPointIcon | undefined): void {
  switch (icon) {
    case 'wifi':
      strokeWifi(ctx);
      break;
    case 'tower':
      strokeTower(ctx);
      break;
    default:
      strokeRouter(ctx);
      break;
  }
}
