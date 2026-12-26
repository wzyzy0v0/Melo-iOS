#include <metal_stdlib>
using namespace metal;

[[stitchable]] half4 lyricsViewportFade(
    float2 position,
    half4 color,
    float4 viewportMap,
    float2 bottomEdge
) {
    float viewportY = viewportMap.x + position.y * viewportMap.y;
    float topStart = viewportMap.z;
    float topEnd = viewportMap.w;
    if (viewportY <= topStart || viewportY >= bottomEdge.y) {
        return half4(0.0h);
    }
    float topAlpha = topEnd > topStart ? smoothstep(topStart, topEnd, viewportY) : 1.0f;
    float bottomAlpha = bottomEdge.y > bottomEdge.x ? 1.0f - smoothstep(bottomEdge.x, bottomEdge.y, viewportY) : 1.0f;
    return color * half(min(topAlpha, bottomAlpha));
}

[[stitchable]] half4 trackSwipeHorizontalFade(
    float2 position,
    half4 color,
    float4 edgeBounds,
    float rightEnd
) {
    float x = position.x + edgeBounds.x;
    if (x <= edgeBounds.y || x >= rightEnd) {
        return half4(0.0h);
    }
    float leadSpan = edgeBounds.z - edgeBounds.y;
    float trailSpan = rightEnd - edgeBounds.w;
    float leadAlpha = leadSpan > 0.0f ? clamp((x - edgeBounds.y) / leadSpan, 0.0f, 1.0f) : 1.0f;
    float trailAlpha = trailSpan > 0.0f ? clamp((rightEnd - x) / trailSpan, 0.0f, 1.0f) : 1.0f;
    return color * half(min(leadAlpha, trailAlpha));
}

[[stitchable]] half4 immersiveBottomFade(
    float2 position,
    half4 color,
    float height,
    float strength
) {
    if (strength <= 0.0005f || height <= 0.5f) {
        return color;
    }
    float v = clamp(position.y / height, 0.0f, 1.0f);
    if (v <= 0.68f) {
        return color;
    }
    float t = clamp((v - 0.68f) / 0.32f, 0.0f, 1.0f);
    float u = pow(t, 1.18f);
    float fade = u * u * (3.0f - 2.0f * u);
    float alpha = 1.0f - fade * clamp(strength, 0.0f, 1.0f);
    return color * half(alpha);
}

[[stitchable]] half4 immersiveHorizontalFade(
    float2 position,
    half4 color,
    float width,
    float leadingFraction,
    float trailingFraction
) {
    if (width <= 0.5f || (leadingFraction <= 0.0005f && trailingFraction <= 0.0005f)) {
        return color;
    }
    float u = clamp(position.x / width, 0.0f, 1.0f);
    float alpha = 1.0f;
    if (leadingFraction > 0.0005f && u < leadingFraction) {
        float t = clamp((leadingFraction - u) / leadingFraction, 0.0f, 1.0f);
        float e = pow(t, 1.18f);
        alpha = min(alpha, 1.0f - e * e * (3.0f - 2.0f * e));
    }
    float trailStart = 1.0f - trailingFraction;
    if (trailingFraction > 0.0005f && u > trailStart) {
        float t = clamp((u - trailStart) / trailingFraction, 0.0f, 1.0f);
        float e = pow(t, 1.18f);
        alpha = min(alpha, 1.0f - e * e * (3.0f - 2.0f * e));
    }
    return color * half(alpha);
}

static float meloHash21(float2 p) {
    p = fract(p * float2(123.34f, 456.21f));
    p += dot(p, p + 45.32f);
    return fract(p.x * p.y);
}

static float meloNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    f = f * f * (3.0f - 2.0f * f);
    float a = meloHash21(i);
    float b = meloHash21(i + float2(1.0f, 0.0f));
    float c = meloHash21(i + float2(0.0f, 1.0f));
    float d = meloHash21(i + float2(1.0f, 1.0f));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

static float meloFbm(float2 p) {
    float v = 0.0f;
    float a = 0.5f;
    float2x2 rot = float2x2(float2(0.80f, 0.60f), float2(-0.60f, 0.80f));
    for (int i = 0; i < 4; i++) {
        v += a * meloNoise(p);
        p = rot * p * 2.02f + float2(1.7f, 9.2f);
        a *= 0.5f;
    }
    return v;
}

static float meloIGN(float2 p) {
    return fract(52.9829189f * fract(dot(p, float2(0.06711056f, 0.00583715f))));
}

static float3 meloSRGBToOklab(float3 c) {
    float3 lin = pow(max(c, float3(0.0f)), float3(2.2f));
    float l = 0.4122214708f * lin.r + 0.5363325363f * lin.g + 0.0514459929f * lin.b;
    float m = 0.2119034982f * lin.r + 0.6806995451f * lin.g + 0.1073969566f * lin.b;
    float s = 0.0883024619f * lin.r + 0.2817188376f * lin.g + 0.6299787005f * lin.b;
    float l_ = pow(max(l, 0.0f), 1.0f / 3.0f);
    float m_ = pow(max(m, 0.0f), 1.0f / 3.0f);
    float s_ = pow(max(s, 0.0f), 1.0f / 3.0f);
    return float3(
        0.2104542553f * l_ + 0.7936177850f * m_ - 0.0040720468f * s_,
        1.9779984951f * l_ - 2.4285922050f * m_ + 0.4505937099f * s_,
        0.0259040371f * l_ + 0.7827717662f * m_ - 0.8086757660f * s_
    );
}

static float3 meloOklabToSRGB(float3 lab) {
    float l_ = lab.x + 0.3963377774f * lab.y + 0.2158037573f * lab.z;
    float m_ = lab.x - 0.1055613458f * lab.y - 0.0638541728f * lab.z;
    float s_ = lab.x - 0.0894841775f * lab.y - 1.2914855480f * lab.z;
    float l = l_ * l_ * l_;
    float m = m_ * m_ * m_;
    float s = s_ * s_ * s_;
    float3 lin = float3(
        4.0767416621f * l - 3.3077115913f * m + 0.2309699292f * s,
        -1.2684380046f * l + 2.6097574011f * m - 0.3413193965f * s,
        -0.0041960863f * l - 0.7034186147f * m + 1.7076147010f * s
    );
    return pow(clamp(lin, 0.0f, 1.0f), float3(1.0f / 2.2f));
}

[[stitchable]] half4 meloFluidBackdrop(
    float2 position,
    half4 color,
    float2 size,
    float time,
    float mode,
    half4 baseCol,
    half4 c0,
    half4 c1,
    half4 c2,
    half4 c3
) {
    float2 uv = float2(position.x / max(1.0f, size.x), position.y / max(1.0f, size.y));
    float3 b = float3(baseCol.rgb);
    float3 k0 = float3(c0.rgb);
    float3 k1 = float3(c1.rgb);
    float3 k2 = float3(c2.rgb);
    float3 k3 = float3(c3.rgb);
    float t = time;
    float3 outCol = b;

    if (mode < 0.5f) {
        // Fluid Silk (domain-warped FBM)
        float2 p = uv * 2.0f - 1.0f;
        p.x *= size.x / max(1.0f, size.y);
        float2 q = float2(
            meloFbm(p * 1.15f + float2(t * 0.22f, -t * 0.17f)),
            meloFbm(p * 1.15f + float2(-t * 0.19f + 3.2f, t * 0.21f + 1.4f))
        );
        float2 r = float2(
            meloFbm(p * 1.45f + 2.0f * q + float2(1.7f, 9.2f) + t * 0.14f),
            meloFbm(p * 1.45f + 2.0f * q + float2(8.3f, 2.8f) - t * 0.12f)
        );
        float f = meloFbm(p * 1.35f + 1.75f * r);
        outCol = mix(b * 0.85f, k0, smoothstep(0.12f, 0.66f, f));
        outCol = mix(outCol, k1, smoothstep(0.18f, 0.82f, length(q) * 0.85f));
        outCol = mix(outCol, k2, smoothstep(0.24f, 0.86f, r.x));
        outCol = mix(outCol, k3, smoothstep(0.42f, 0.94f, r.y) * 0.70f);
        float ridge = smoothstep(0.50f, 0.82f, f) * smoothstep(0.28f, 0.76f, q.x);
        outCol += (k0 + k2) * 0.18f * ridge;
    } else if (mode < 1.5f) {
        // Aurora Ribbons
        outCol = b * 0.72f;
        for (int i = 0; i < 4; i++) {
            float fi = float(i);
            float freq = 2.6f + fi * 0.65f;
            float wave =
                sin(uv.x * freq + t * (0.58f + fi * 0.15f) + fi * 1.9f) * 0.11f +
                cos(uv.x * (freq * 0.55f) - t * 0.36f + fi * 2.4f) * 0.06f +
                (meloNoise(float2(uv.x * 3.5f + t * 0.25f, fi * 4.1f)) - 0.5f) * 0.08f;
            float centerY = 0.24f + fi * 0.18f + wave;
            float dist = abs(uv.y - centerY);
            float core = exp(-dist * 17.0f);
            float trail = exp(-max(0.0f, uv.y - centerY) * 5.0f) * smoothstep(centerY - 0.06f, centerY + 0.02f, uv.y);
            float shimmer = 0.75f + 0.25f * sin(uv.x * 16.0f + t * 1.4f + fi * 3.0f);
            float3 band = i == 0 ? k0 : (i == 1 ? k1 : (i == 2 ? k2 : k3));
            outCol += band * (core * 0.56f + trail * 0.38f) * shimmer;
        }
    } else {
        // Soft Flow (Oklab perceptually uniform blending)
        float2 aspect = float2(size.x / max(1.0f, size.y), 1.0f);
        float2 p = uv * aspect;
        float2 flow = float2(
            sin(p.y * 1.9f + t * 0.48f) * 0.11f,
            cos(p.x * 1.7f - t * 0.42f) * 0.11f
        );
        float2 pf = p + flow;
        float2 o0 = float2(0.24f + 0.24f * sin(t * 0.52f + 0.2f), 0.30f + 0.22f * cos(t * 0.44f + 0.8f)) * aspect;
        float2 o1 = float2(0.76f + 0.22f * cos(t * 0.48f + 1.4f), 0.68f + 0.22f * sin(t * 0.58f + 0.4f)) * aspect;
        float2 o2 = float2(0.70f + 0.21f * sin(t * 0.62f + 2.6f), 0.24f + 0.21f * cos(t * 0.50f + 2.1f)) * aspect;
        float2 o3 = float2(0.28f + 0.20f * cos(t * 0.54f + 3.8f), 0.76f + 0.19f * sin(t * 0.46f + 3.1f)) * aspect;

        float wb = 0.28f;
        float w0 = exp(-dot(pf - o0, pf - o0) * 2.0f) * 1.40f;
        float w1 = exp(-dot(pf - o1, pf - o1) * 2.0f) * 1.35f;
        float w2 = exp(-dot(pf - o2, pf - o2) * 2.2f) * 1.25f;
        float w3 = exp(-dot(pf - o3, pf - o3) * 2.1f) * 1.15f;
        float3 labSum =
            meloSRGBToOklab(b) * wb +
            meloSRGBToOklab(k0) * w0 +
            meloSRGBToOklab(k1) * w1 +
            meloSRGBToOklab(k2) * w2 +
            meloSRGBToOklab(k3) * w3;
        outCol = meloOklabToSRGB(labSum / (wb + w0 + w1 + w2 + w3));
    }

    float dither = (meloIGN(position) - 0.5f) / 255.0f;
    float3 finalCol = clamp(outCol + dither, 0.0f, 1.0f);
    return half4(half3(finalCol), half(1.0h));
}
