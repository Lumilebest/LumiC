#version 440
// Matière visqueuse : jusqu'à 5 boîtes arrondies fusionnées (minimum lissé),
// plus le bord de l'écran, auquel elles se raccordent. Compiler : voir shaders/build.sh
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float k;        // viscosité : distance à laquelle deux formes se soudent
    float film;     // position du bord (0 = pas de bord)
    float flip;     // 1 = le bord est en bas
    float gloss;    // force du contour
    float shadow;   // opacité de l\'ombre portée (0 = aucune)
    vec2 res;
    vec2 off;       // position de cette surface dans le repère commun
    vec4 b0;        // centre x, centre y, demi-largeur, demi-hauteur
    vec4 b1;
    vec4 b2;
    vec4 b3;
    vec4 b4;
    vec4 radii;     // x : b0 b1 b2, y : b3, z : b4
    vec4 fill;
    vec4 glow;
};
float smin(float a, float b) {
    float h = max(k - abs(a - b), 0.0) / max(k, 0.001);
    return min(a, b) - h * h * k * 0.25;
}
float box(vec2 p, vec4 b, float r) {
    if (b.z <= 0.0 || b.w <= 0.0) return 1e4;
    r = min(r, min(b.z, b.w));
    vec2 q = abs(p - b.xy) - b.zw + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}
float hash(float n) { return fract(sin(n * 127.1) * 43758.5453); }
float scene(vec2 p) {
    float d = smin(box(p, b0, radii.x), box(p, b1, radii.x));
    d = smin(d, box(p, b2, radii.x));
    if (film > 0.0) d = smin(d, p.y - film);
    d = smin(d, box(p, b3, radii.y));
    d = smin(d, box(p, b4, radii.z));
    return d;
}
void main() {
    vec2 p = qt_TexCoord0 * res;
    if (flip > 0.5) p.y = res.y - p.y;
    p += off;
    float d = scene(p);
    // La soudure déforme la distance : on la ramène en vrais pixels, sinon
    // le trait et l'anticrénelage s'épaississent dans les raccords.
    vec2 g = vec2(scene(p + vec2(0.5, 0.0)) - scene(p - vec2(0.5, 0.0)),
                  scene(p + vec2(0.0, 0.5)) - scene(p - vec2(0.0, 0.5)));
    d /= clamp(length(g), 0.35, 1.5);
    float a = clamp(0.5 - d, 0.0, 1.0);

    // Ombre portée (menus seulement), fondue à la jonction avec la barre.
    // Toujours sous le seuil ignore_alpha d'Hyprland : jamais floutée.
    float sh = 0.0;
    if (shadow > 0.0 && a < 1.0) {
        float ds = max(scene(p - vec2(0.0, 5.0)), 0.0);
        float t = clamp(1.0 - ds / 24.0, 0.0, 1.0);
        sh = shadow * t * t * smoothstep(0.0, 26.0, p.y - off.y);
    }
    if (a <= 0.0 && sh <= 0.0) { fragColor = vec4(0.0); return; }

    float line = clamp(1.5 - abs(d + 1.0), 0.0, 1.0);    // 1 px net, juste à l'intérieur
    float near = 1.0 - smoothstep(40.0, 260.0, p.y);     // plus vif près de la barre
    vec3 body = fill.rgb / max(fill.a, 0.001);           // Qt prémultiplie les couleurs
    vec3 col = mix(body, glow.rgb, gloss * 0.045 * near);
    col = mix(col, glow.rgb, gloss * line * mix(0.20, 0.42, near));
    col += (hash(dot(gl_FragCoord.xy, vec2(0.0671, 0.5837))) - 0.5) / 255.0;   // évite les paliers du dégradé
    a *= fill.a;
    fragColor = vec4(clamp(col, 0.0, 1.0) * a, a + sh * (1.0 - a)) * qt_Opacity;
}
