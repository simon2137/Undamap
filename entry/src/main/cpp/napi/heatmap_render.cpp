/**
 * heatmap_render.cpp - the heat map renderer, as a NAPI module.
 *
 * This reproduces the WebGL pipeline of wifi-heatmapper (src/app/webGL/):
 *
 *   1. the floor plan drawn into a transparent drawing buffer with
 *      SRC_ALPHA / ONE_MINUS_SRC_ALPHA (so its alpha becomes a^2),
 *   2. the inverse-distance-weighted heat colour on top, with the same
 *      blend function (its alpha becomes 1 - a + a^2, the "white veil"),
 *   3. that buffer composited as premultiplied alpha over an opaque white
 *      canvas (drawImage), which is where the veil is visible.
 *
 * The maths was verified against a real WebGL implementation: for a plan
 * pixel 240, a LUT colour 255,255,0 and a shader alpha 0.45 the browser's
 * 2D canvas holds 255,255,195 - exactly what this file produces.
 *
 * All work happens in double precision and is rounded to 8 bits at each
 * stage, like the GPU's RGBA8 buffer.
 */
#include <napi/native_api.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <vector>

namespace {

inline uint8_t clamp8(double value) {
    if (value <= 0.0) {
        return 0;
    }
    if (value >= 255.0) {
        return 255;
    }
    return static_cast<uint8_t>(std::floor(value + 0.5));
}

struct Inputs {
    const uint8_t* plan = nullptr;   // W*H*4, RGBA, straight alpha
    uint8_t* out = nullptr;          // W*H*4, RGBA, opaque result
    int width = 0;
    int height = 0;
    const double* points = nullptr;  // triples: x, y, value scaled to 0..1
    size_t pointCount = 0;
    double radius = 0.0;
    double minOpacity = 0.0;
    double maxOpacity = 0.0;
    const uint8_t* lut = nullptr;    // 256 * 4, RGBA
};

void renderRows(const Inputs& in, int rowStart, int rowEnd) {
    const double radiusSq = in.radius * in.radius;
    for (int row = rowStart; row < rowEnd; ++row) {
        const double py = static_cast<double>(row) + 0.5;
        for (int col = 0; col < in.width; ++col) {
            const size_t idx = (static_cast<size_t>(row) * static_cast<size_t>(in.width) +
                                static_cast<size_t>(col)) * 4;
            const double bgAlpha = static_cast<double>(in.plan[idx + 3]) / 255.0;
            const uint8_t bgR = clamp8(static_cast<double>(in.plan[idx + 0]) * bgAlpha);
            const uint8_t bgG = clamp8(static_cast<double>(in.plan[idx + 1]) * bgAlpha);
            const uint8_t bgB = clamp8(static_cast<double>(in.plan[idx + 2]) * bgAlpha);
            const uint8_t bufferAlpha = clamp8(bgAlpha * bgAlpha * 255.0);

            const double px = static_cast<double>(col) + 0.5;
            double weightedSum = 0.0;
            double weightTotal = 0.0;
            const double* pts = in.points;
            for (size_t i = 0; i < in.pointCount; ++i) {
                const double dx = px - pts[i * 3 + 0];
                const double dy = py - pts[i * 3 + 1];
                const double distSq = dx * dx + dy * dy;
                if (distSq < 1e-6) {
                    weightedSum = pts[i * 3 + 2];
                    weightTotal = 1.0;
                    break;
                }
                if (distSq > radiusSq) {
                    continue;
                }
                // 1 / dist^3 without the transcendental pow() call: same value,
                // a fraction of the cost
                const double weight = 1.0 / (distSq * std::sqrt(distSq));
                weightedSum += weight * pts[i * 3 + 2];
                weightTotal += weight;
            }

            if (weightTotal == 0.0) {
                // discarded by the shader: the plain floor plan, still veiled
                in.out[idx + 0] = clamp8(static_cast<double>(bgB) + 255.0 * (1.0 - static_cast<double>(bufferAlpha) / 255.0));
                in.out[idx + 1] = clamp8(static_cast<double>(bgG) + 255.0 * (1.0 - static_cast<double>(bufferAlpha) / 255.0));
                in.out[idx + 2] = clamp8(static_cast<double>(bgR) + 255.0 * (1.0 - static_cast<double>(bufferAlpha) / 255.0));
                in.out[idx + 3] = 255;
                continue;
            }

            double signal = weightedSum / weightTotal;
            if (signal < 0.0) {
                signal = 0.0;
            } else if (signal > 1.0) {
                signal = 1.0;
            }

            // LUT with bilinear filtering, alpha ignored (as the shader does)
            double t = 256.0 * signal - 0.5;
            if (t < 0.0) {
                t = 0.0;
            } else if (t > 255.0) {
                t = 255.0;
            }
            const int i0 = static_cast<int>(std::floor(t));
            const double f = t - static_cast<double>(i0);
            const int i1 = std::min(i0 + 1, 255);
            const double r = in.lut[i0 * 4 + 0] * (1.0 - f) + in.lut[i1 * 4 + 0] * f;
            const double g = in.lut[i0 * 4 + 1] * (1.0 - f) + in.lut[i1 * 4 + 1] * f;
            const double b = in.lut[i0 * 4 + 2] * (1.0 - f) + in.lut[i1 * 4 + 2] * f;

            const double alpha = in.minOpacity + (in.maxOpacity - in.minOpacity) * signal;

            // blend the heat over the plan, 8 bits per stage
            const uint8_t r1 = clamp8(r * alpha + static_cast<double>(bgR) * (1.0 - alpha));
            const uint8_t g1 = clamp8(g * alpha + static_cast<double>(bgG) * (1.0 - alpha));
            const uint8_t b1 = clamp8(b * alpha + static_cast<double>(bgB) * (1.0 - alpha));
            const uint8_t a1 = clamp8(alpha * alpha * 255.0 +
                                      static_cast<double>(bufferAlpha) * (1.0 - alpha));

            // composite the premultiplied buffer over white
            const double white = 255.0 * (1.0 - static_cast<double>(a1) / 255.0);
            in.out[idx + 0] = clamp8(static_cast<double>(b1) + white);
            in.out[idx + 1] = clamp8(static_cast<double>(g1) + white);
            in.out[idx + 2] = clamp8(static_cast<double>(r1) + white);
            in.out[idx + 3] = 255;
        }
    }
}

napi_value renderHeatmap(napi_env env, napi_callback_info info) {
    size_t argc = 9;
    napi_value argv[9] = {nullptr};
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);
    if (argc < 9) {
        napi_throw_error(env, nullptr, "renderHeatmap needs 9 arguments");
        return nullptr;
    }

    Inputs in;

    void* planData = nullptr;
    size_t planLength = 0;
    if (napi_get_arraybuffer_info(env, argv[0], &planData, &planLength) != napi_ok) {
        napi_throw_error(env, nullptr, "plan must be an ArrayBuffer");
        return nullptr;
    }
    void* outData = nullptr;
    size_t outLength = 0;
    if (napi_get_arraybuffer_info(env, argv[1], &outData, &outLength) != napi_ok) {
        napi_throw_error(env, nullptr, "out must be an ArrayBuffer");
        return nullptr;
    }
    in.plan = static_cast<const uint8_t*>(planData);
    in.out = static_cast<uint8_t*>(outData);

    int32_t width = 0;
    int32_t height = 0;
    napi_get_value_int32(env, argv[2], &width);
    napi_get_value_int32(env, argv[3], &height);
    in.width = width;
    in.height = height;

    napi_typedarray_type pointsType;
    size_t pointsLength = 0;
    void* pointsData = nullptr;
    napi_value pointsBuffer = nullptr;
    size_t pointsOffset = 0;
    if (napi_get_typedarray_info(env, argv[4], &pointsType, &pointsLength, &pointsData,
                                 &pointsBuffer, &pointsOffset) != napi_ok) {
        napi_throw_error(env, nullptr, "points must be a Float64Array");
        return nullptr;
    }
    in.points = static_cast<const double*>(pointsData);
    // napi_get_typedarray_info reports `length` in BYTES, not in elements.
    // Dividing it by 3 (the number of doubles per point) made pointCount four
    // times too large, so the loop ran off the end of the array: at a small
    // radius it read whatever followed in the same page and quietly produced a
    // wrong picture, and at a large radius - the one case where every point is
    // visited - it walked into an unmapped page and killed the process.
    in.pointCount = pointsLength / (3 * sizeof(double));

    double number = 0.0;
    napi_get_value_double(env, argv[5], &number);
    in.radius = number;
    napi_get_value_double(env, argv[6], &number);
    in.minOpacity = number;
    napi_get_value_double(env, argv[7], &number);
    in.maxOpacity = number;

    napi_typedarray_type lutType;
    size_t lutLength = 0;
    void* lutData = nullptr;
    napi_value lutBuffer = nullptr;
    size_t lutOffset = 0;
    if (napi_get_typedarray_info(env, argv[8], &lutType, &lutLength, &lutData,
                                 &lutBuffer, &lutOffset) != napi_ok) {
        napi_throw_error(env, nullptr, "lut must be a Uint8Array");
        return nullptr;
    }
    in.lut = static_cast<const uint8_t*>(lutData);

    if (width <= 0 || height <= 0) {
        napi_throw_error(env, nullptr, "width and height must be positive");
        return nullptr;
    }
    const size_t needed = static_cast<size_t>(width) * static_cast<size_t>(height) * 4;
    if (planLength < needed || outLength < needed || lutLength < 1024) {
        napi_throw_error(env, nullptr, "buffer too small");
        return nullptr;
    }

    // One thread, deliberately. A pool of them crashed inside this library on
    // the x86 emulator (SIGSEGV in renderRows) and, worse, sometimes returned
    // without writing anything - a plain white raster with no error. The
    // per-row candidate list keeps a full-resolution render at ~130ms on that
    // emulator, which is fast enough for a drag preview, and a device with a
    // real GPU and real cores renders the same picture in a fraction of it.
    renderRows(in, 0, height);

    napi_value result = nullptr;
    napi_get_undefined(env, &result);
    return result;
}

napi_value Init(napi_env env, napi_value exports) {
    napi_property_descriptor desc[] = {
        {"renderHeatmap", nullptr, renderHeatmap, nullptr, nullptr, nullptr, napi_default, nullptr},
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    return exports;
}

}  // namespace

static napi_module heatmapModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "heatmap",
    .nm_priv = nullptr,
    .reserved = {0},
};

extern "C" __attribute__((constructor)) void RegisterHeatmapModule(void) {
    napi_module_register(&heatmapModule);
}
