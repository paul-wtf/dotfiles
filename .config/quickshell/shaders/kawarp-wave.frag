// SPDX-License-Identifier: GPL-3.0-only
// Ported from Radiant Lyrics (meowarex/TidalLuna-Plugins, cover-swap/backdrop-wave.ts),
// which bases it on visiuun's DJ cover transitions (visiuun/tidaluna-plugins).
// Replaces kawarp's linear crossfade between the old and the new blurred cover.
// See ../LICENSES/GPL-3.0.txt.
#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float amount;
    float clock;
};

layout(binding = 1) uniform sampler2D oldBlur;
layout(binding = 2) uniform sampler2D newBlur;

float rnd2(vec2 q) {
    q = fract(q * vec2(123.34, 456.21));
    q += dot(q, q + 45.32);
    return fract(q.x * q.y);
}

float vnoise(vec2 q) {
    vec2 k = floor(q);
    vec2 w = fract(q);
    w = w * w * (3.0 - 2.0 * w);
    return mix(mix(rnd2(k), rnd2(k + vec2(1.0, 0.0)), w.x),
               mix(rnd2(k + vec2(0.0, 1.0)), rnd2(k + vec2(1.0, 1.0)), w.x), w.y);
}

float octaves(vec2 q) {
    float acc = 0.0;
    float amp = 0.5;
    for (int k = 0; k < 4; k++) {
        acc += amp * vnoise(q);
        q = q * 2.03 + 17.1;
        amp *= 0.5;
    }
    return acc;
}

void main() {
    vec2 uv = qt_TexCoord0;
    float lin = clamp(amount, 0.0, 1.0);
    float eased = lin * lin * (3.0 - 2.0 * lin);
    float busy = step(0.002, eased) * step(eased, 0.998);
    float w = uv.x * 0.74 + uv.y * 0.26 + sin(uv.y * 7.0 + clock * 1.7) * 0.045
            + (octaves(uv * 3.0 + vec2(0.0, clock * 0.08)) - 0.47) * 0.16;
    float gap = w - mix(-0.2, 1.2, eased);
    float side = smoothstep(-0.03, 0.03, gap);
    float bulge = exp(-abs(gap) * 9.0) * busy;
    float wiggle = sin(gap * 70.0 - clock * 5.0) * exp(-abs(gap) * 7.0) * busy;
    vec2 shove = vec2(0.74, 0.26) * (bulge * 0.07 + wiggle * 0.018);
    vec4 before = texture(oldBlur, uv + shove);
    vec4 after = texture(newBlur, uv - shove);
    vec4 shade = mix(after, before, side);
    shade.rgb *= 1.0 + wiggle * 0.18;
    shade.rgb += exp(-abs(gap) * 30.0) * 0.12 * busy;
    fragColor = shade;
}
