// SPDX-License-Identifier: MIT
// Ported from @kawarp/core 1.2.0 (KAWASE_BLUR_SHADER), Copyright (c) 2026 Better Lyrics.
// See ../LICENSES/MIT-kawarp.txt.
#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 resolution;
    float offset;
};

layout(binding = 1) uniform sampler2D source;

void main() {
    vec2 texelSize = 1.0 / resolution;
    vec4 color = vec4(0.0);
    color += texture(source, qt_TexCoord0 + vec2(-offset, -offset) * texelSize);
    color += texture(source, qt_TexCoord0 + vec2(offset, -offset) * texelSize);
    color += texture(source, qt_TexCoord0 + vec2(-offset, offset) * texelSize);
    color += texture(source, qt_TexCoord0 + vec2(offset, offset) * texelSize);
    fragColor = color * 0.25;
}
