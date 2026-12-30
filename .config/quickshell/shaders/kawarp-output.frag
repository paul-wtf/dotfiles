// SPDX-License-Identifier: MIT
// Ported from @kawarp/core 1.2.0 (DOMAIN_WARP_SHADER followed by OUTPUT_SHADER),
// Copyright (c) 2026 Better Lyrics. See ../LICENSES/MIT-kawarp.txt.
//
// kawarp renders the warp into a canvas-sized buffer and the output pass reads
// it back pixel for pixel; at scale 1 that is the identity, so both run here in
// one pass. The last three steps are the CSS Radiant Lyrics puts on the canvas:
// contrast(), brightness() for its auto-darken, and opacity over a black box.
// The soft ceiling on luminance after them is not theirs.
#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 resolution;
    float time;
    float intensity;
    float saturation;
    float dithering;
    float contrast;
    float brightness;
    float canvasOpacity;
    float lumaKnee;
    float lumaCeil;
};

layout(binding = 1) uniform sampler2D source;

vec3 mod289(vec3 x) { return x - floor(x * (1.0 / 289.0)) * 289.0; }
vec2 mod289(vec2 x) { return x - floor(x * (1.0 / 289.0)) * 289.0; }
vec3 permute(vec3 x) { return mod289(((x * 34.0) + 1.0) * x); }

float snoise(vec2 v) {
    const vec4 C = vec4(0.211324865405187, 0.366025403784439,
                        -0.577350269189626, 0.024390243902439);
    vec2 i = floor(v + dot(v, C.yy));
    vec2 x0 = v - i + dot(i, C.xx);
    vec2 i1 = (x0.x > x0.y) ? vec2(1.0, 0.0) : vec2(0.0, 1.0);
    vec4 x12 = x0.xyxy + C.xxzz;
    x12.xy -= i1;
    i = mod289(i);
    vec3 p = permute(permute(i.y + vec3(0.0, i1.y, 1.0)) + i.x + vec3(0.0, i1.x, 1.0));
    vec3 m = max(0.5 - vec3(dot(x0, x0), dot(x12.xy, x12.xy), dot(x12.zw, x12.zw)), 0.0);
    m = m * m;
    m = m * m;
    vec3 x = 2.0 * fract(p * C.www) - 1.0;
    vec3 h = abs(x) - 0.5;
    vec3 ox = floor(x + 0.5);
    vec3 a0 = x - ox;
    m *= 1.79284291400159 - 0.85373472095314 * (a0 * a0 + h * h);
    vec3 g;
    g.x = a0.x * x0.x + h.x * x0.y;
    g.yz = a0.yz * x12.xz + h.yz * x12.yw;
    return 130.0 * dot(m, g);
}

float hash(vec3 p) {
    p = fract(p * 0.1031);
    p += dot(p, p.zyx + 31.32);
    return fract((p.x + p.y) * p.z);
}

void main() {
    // WebGL's texture coordinates grow upwards; keep its orientation.
    vec2 uv = vec2(qt_TexCoord0.x, 1.0 - qt_TexCoord0.y);

    float t = time * 0.05;
    vec2 center = uv - 0.5;
    float centerWeight = 1.0 - smoothstep(0.0, 0.7, length(center));
    float n1 = snoise(uv * 0.35 + vec2(t, t * 0.7));
    float n2 = snoise(uv * 0.35 + vec2(-t * 0.8, t * 0.5) + vec2(50.0, 50.0));
    float n3 = snoise(uv * 0.9 + vec2(t * 1.2, -t) + vec2(100.0, 0.0));
    float n4 = snoise(uv * 0.9 + vec2(-t, t * 1.1) + vec2(0.0, 100.0));
    vec2 warp = vec2(n1 * 0.65 + n3 * 0.35, n2 * 0.65 + n4 * 0.35) * centerWeight;
    vec2 warpedUV = clamp(uv + warp * intensity, 0.0, 1.0);

    vec4 color = texture(source, warpedUV);

    float vignette = 1.0 - dot(center, center) * 0.3;
    color.rgb *= vignette;
    float gray = dot(color.rgb, vec3(0.299, 0.587, 0.114));
    color.rgb = mix(vec3(gray), color.rgb, saturation);
    vec2 pixelPos = floor(uv * resolution);
    float noise = hash(vec3(pixelPos, floor(time * 60.0)));
    color.rgb += (noise - 0.5) * dithering;

    color.rgb = clamp((color.rgb - 0.5) * contrast + 0.5, 0.0, 1.0);
    color.rgb = clamp(color.rgb * brightness, 0.0, 1.0);
    vec3 c = color.rgb * canvasOpacity;
    float L = dot(pow(c, vec3(2.2)), vec3(0.2126, 0.7152, 0.0722));
    if (L > lumaKnee) {
        float span = lumaCeil - lumaKnee;
        float capped = lumaKnee + span * (1.0 - exp(-(L - lumaKnee) / span));
        c *= pow(capped / L, 1.0 / 2.2);
    }
    fragColor = vec4(c, 1.0) * qt_Opacity;
}
