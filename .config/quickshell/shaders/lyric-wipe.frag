// Radiant Lyrics' syllable wipe: its three background layers (a feather bump
// centred on the edge, solid lit up to the edge, the dim base) add up to "lit
// up to the edge, then a linear fade to dim over half the feather". This layer
// is the lit text; the dim text lies underneath.
#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float edge;       // px from the left of the source
    float feather;    // px, the full feather width F
    float sourceWidth;
};

layout(binding = 1) uniform sampler2D source;

void main() {
    float x = qt_TexCoord0.x * sourceWidth;
    float a = x <= edge ? 1.0 : clamp(1.0 - (x - edge) / max(feather * 0.5, 0.001), 0.0, 1.0);
    fragColor = texture(source, qt_TexCoord0) * a * qt_Opacity;
}
