#version 440
// Disque rempli de liquide : level = 0..1, phase = déplacement de la vague.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float level;
    float phase;
    float size;
    vec4 fill;
    vec4 back;
};
void main() {
    vec2 p = (qt_TexCoord0 - 0.5) * 2.0;
    float R = 0.96;
    float px = 2.0 / size;
    float d = length(p) - R;
    float a = clamp(0.5 - d / px, 0.0, 1.0);
    float amp = 0.05 * smoothstep(0.0, 0.15, level) * smoothstep(1.0, 0.85, level);
    float y0 = 1.0 - 2.0 * level;
    float front = y0 + amp * sin(p.x * 3.6 + phase * 2.0);
    float f = clamp(0.5 + (p.y - front) / px, 0.0, 1.0);
    vec3 col = mix(back.rgb, fill.rgb, f * 0.55);
    a *= qt_Opacity;
    fragColor = vec4(clamp(col, 0.0, 1.0) * a, a);
}
