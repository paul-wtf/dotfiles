// Gives the lit tower windows of the wallpaper the accent's hue.
#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec3 accentHsl;    // each 0..1
};

layout(binding = 1) uniform sampler2D source;

// Hue in degrees and HSL saturation of the teal the windows are painted in: an
// accent with these values leaves the picture as it is.
const float paintedHue = 170.0;
const float paintedSat = 0.5735;

vec3 hslToRgb(float h, float s, float l) {
    vec3 k = clamp(abs(mod(h / 60.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0);
    return l + s * (1.0 - abs(2.0 * l - 1.0)) * (k - 0.5);
}

void main() {
    vec4 color = texture(source, qt_TexCoord0);
    vec3 c = color.rgb;
    float hi = max(c.r, max(c.g, c.b));
    float lo = min(c.r, min(c.g, c.b));
    float d = max(hi - lo, 1e-5);
    float hue = 60.0 * (hi == c.g ? 2.0 + (c.b - c.r) / d
                      : hi == c.b ? 4.0 + (c.r - c.g) / d
                                  : mod((c.g - c.b) / d, 6.0));

    // Wide enough for the far tower, whose windows are green (115), and for the
    // faint glow. The grey-violet rest starts at a hue of 190.
    float lit = smoothstep(0.06, 0.12, d / max(hi, 1e-5))
              * smoothstep(105.0, 110.0, hue) * (1.0 - smoothstep(175.0, 190.0, hue));

    // Near the painted hue the pixels keep their differences in hue.
    float turn = mod(accentHsl.x * 360.0 - paintedHue + 180.0, 360.0) - 180.0;
    float keep = 1.0 - smoothstep(0.0, 30.0, abs(turn));
    float l = (hi + lo) / 2.0;
    float s = d / max(1.0 - abs(2.0 * l - 1.0), 1e-5);
    vec3 tinted = hslToRgb(accentHsl.x * 360.0 + (hue - paintedHue) * keep,
                           min(s * accentHsl.y / paintedSat, 1.0), l);

    fragColor = vec4(mix(c, tinted, lit), color.a) * qt_Opacity;
}
