// Radiant Lyrics' panel mask:
// linear-gradient(to bottom, transparent 0%, #fff 10%, #fff 95%, transparent 100%)
#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
};

layout(binding = 1) uniform sampler2D source;

void main() {
    float y = qt_TexCoord0.y;
    float a = clamp(y / 0.10, 0.0, 1.0) * clamp((1.0 - y) / 0.05, 0.0, 1.0);
    fragColor = texture(source, qt_TexCoord0) * a * qt_Opacity;
}
