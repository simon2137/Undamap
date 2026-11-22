/**
 * The native heat map renderer of libheatmap.so.
 *
 * Renders the floor plan and the heat layer into `out` exactly as the web
 * app's WebGL pipeline does; see src/main/cpp/napi/heatmap_render.cpp.
 */
export const renderHeatmap: (
  plan: ArrayBuffer,
  out: ArrayBuffer,
  width: number,
  height: number,
  points: Float64Array,
  radius: number,
  minOpacity: number,
  maxOpacity: number,
  lut: Uint8Array
) => void;
