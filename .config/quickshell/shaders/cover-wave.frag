// SPDX-License-Identifier: GPL-3.0-only
// Ported from Radiant Lyrics (meowarex/TidalLuna-Plugins, cover-swap/art-wave.ts),
// which bases its cover transitions on visiuun's DJ transitions
// (visiuun/tidaluna-plugins). See ../LICENSES/GPL-3.0.txt.
// Without a running swap (progress 1, no pulse) it draws the cover with
// rounded, antialiased corners.
#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;    // 0 old, 1 new
    float clock;       // seconds since the swap started
    float pulse;       // song change pulse
    float pulseAge;    // seconds since the pulse
    float jitter;
    float fade;
    vec2 sizePx;
    float cornerPx;
    vec3 hue;          // the new cover's colour
    vec2 fitOld;       // cover crop
    vec2 fitNew;
};

layout(binding = 1) uniform sampler2D oldArt;
layout(binding = 2) uniform sampler2D newArt;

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
float edgeDist(vec2 uv) {
    vec2 q = abs(uv - 0.5) * sizePx - (sizePx * 0.5 - cornerPx);
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - cornerPx;
}
vec2 mirrorUv(vec2 uv) { return 1.0 - abs(1.0 - mod(uv, 2.0)); }
vec3 oldAt(vec2 uv) { return texture(oldArt, (mirrorUv(uv) - 0.5) * fitOld + 0.5).rgb; }
vec3 newAt(vec2 uv) { return texture(newArt, (mirrorUv(uv) - 0.5) * fitNew + 0.5).rgb; }
vec3 oldFringe(vec2 uv, vec2 off) { return vec3(oldAt(uv + off).r, oldAt(uv).g, oldAt(uv - off).b); }
vec3 newFringe(vec2 uv, vec2 off) { return vec3(newAt(uv + off).r, newAt(uv).g, newAt(uv - off).b); }

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 fromMid = uv - 0.5;
    float radial = length(fromMid);
    float mask = smoothstep(0.75, -0.75, edgeDist(uv));

    float swell = pulseAge > 0.0 ? exp(-abs(radial - pulseAge * 0.85) * 13.0) * pulse : 0.0;
    vec2 bentUv = 0.5 + fromMid + normalize(fromMid + 1e-5) * swell * 0.04;
    vec2 aberr = fromMid * (0.05 * swell);
    float busy = step(0.002, progress) * step(progress, 0.998);

    float w = uv.x * 0.74 + uv.y * 0.26 + sin(uv.y * 7.0 + clock * 1.7) * 0.045
            + (octaves(uv * 3.0 + jitter + vec2(0.0, clock * 0.08)) - 0.47) * 0.16;
    float gap = w - mix(-0.2, 1.2, progress);
    float side = smoothstep(-0.01, 0.01, gap);
    float bulge = exp(-abs(gap) * 9.0) * busy;
    float wiggle = sin(gap * 70.0 - clock * 5.0) * exp(-abs(gap) * 7.0) * busy;
    vec2 shove = vec2(0.74, 0.26) * (bulge * 0.07 + wiggle * 0.018);
    vec3 shade = mix(newFringe(bentUv - shove, aberr + vec2(0.01 * bulge, 0.0)),
                     oldFringe(bentUv + shove, aberr + vec2(0.02 * bulge, 0.0)), side);
    shade *= 1.0 + wiggle * 0.18;
    float shine = (exp(-abs(gap) * 45.0) * 1.4 + exp(-abs(gap) * 8.0) * 0.25) * busy;

    vec3 hueLight = mix(hue, vec3(1.0), 0.55);
    float headroom = 1.0 - 0.65 * dot(shade, vec3(0.3, 0.6, 0.1));
    shade += shine * 0.3 * hueLight * headroom;
    shade += swell * 0.1 * headroom;

    fragColor = vec4(shade, 1.0) * mask * fade * qt_Opacity;
}
