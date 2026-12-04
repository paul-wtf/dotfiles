// SPDX-License-Identifier: MIT
// Ported from @kawarp/core 1.2.0 (TINT_SHADER), Copyright (c) 2026 Better Lyrics.
// See ../LICENSES/MIT-kawarp.txt.
#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec3 tintColor;
    float tintIntensity;
};

layout(binding = 1) uniform sampler2D source;

void main() {
    vec4 color = texture(source, qt_TexCoord0);
    float luma = dot(color.rgb, vec3(0.299, 0.587, 0.114));
    float darkMask = 1.0 - smoothstep(0.0, 0.5, luma);
    color.rgb = mix(color.rgb, tintColor, darkMask * tintIntensity);
    fragColor = color;
}
