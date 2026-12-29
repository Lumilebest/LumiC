#!/usr/bin/env python3
"""Palette LumiShell à partir d'une miniature PPM (P6) d'un fond d'écran.

Appelé par extract-theme.sh (qui décode l'image avec vips ou magick).
Uniquement la bibliothèque standard : aucune dépendance Python.

Méthode, entièrement en OKLab / OKLCH (espace perceptuel : une même
distance = une même différence VUE, ce qui n'est pas le cas en HSL où
un pixel presque noir peut avoir une saturation de 100 %) :
  1. les pixels sont regroupés en cases RGB 4 bits, puis un k-means
     pondéré (init déterministe) en OKLab donne ~12 couleurs
     représentatives avec leur part de l'image ;
  2. chaque couleur reçoit un score de « présence » : chroma réel x
     part de l'image^0.5 x confiance en luminosité (les très sombres et
     très claires ont une teinte peu fiable). Les scores sont cumulés
     par famille de teintes (±22°) ;
  3. accent / accent2 / accent3 = les familles les plus fortes, à au
     moins 38° l'une de l'autre ; sinon teintes dérivées (analogues) ;
  4. tout est reconstruit en OKLCH avec une luminosité maîtrisée et le
     CHROMA de l'image conservé (fond pastel -> accents doux, fond néon
     -> accents vifs), ramené dans le gamut sRGB sans décaler la teinte ;
  5. contrastes WCAG garantis : texte >= 7:1 sur surfaceHi, textDim et
     accents >= 4.5:1 sur surfaceHi (donc bien plus sur bg) ;
  6. les fonds sont teintés par la teinte qui OCCUPE le plus l'image
     (cohérence avec le fond d'écran), les couleurs d'état (danger,
     succès, alerte) légèrement harmonisées vers l'accent.
"""
import json
import math
import sys

# ---------------------------------------------------------------- couleurs

LIN = [((i / 255) / 12.92) if i <= 10 else (((i / 255) + 0.055) / 1.055) ** 2.4 for i in range(256)]


def lin_to_oklab(r, g, b):
    l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
    m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
    s = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b
    l, m, s = l ** (1 / 3), m ** (1 / 3), s ** (1 / 3)
    return (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)


def oklab_to_lin(L, a, b):
    l = (L + 0.3963377774 * a + 0.2158037573 * b) ** 3
    m = (L - 0.1055613458 * a - 0.0638541728 * b) ** 3
    s = (L - 0.0894841775 * a - 1.2914855480 * b) ** 3
    return (4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)


def lch_to_lin(L, C, h):
    return oklab_to_lin(L, C * math.cos(math.radians(h)), C * math.sin(math.radians(h)))


def in_gamut(rgb, eps=1e-4):
    return all(-eps <= c <= 1 + eps for c in rgb)


def lch(L, C, h):
    """OKLCH -> sRGB linéaire dans le gamut (chroma réduit si besoin, teinte et luminosité gardées)."""
    L = min(max(L, 0.0), 1.0)
    rgb = lch_to_lin(L, C, h)
    if not in_gamut(rgb):
        lo, hi = 0.0, C
        for _ in range(20):
            mid = (lo + hi) / 2
            if in_gamut(lch_to_lin(L, mid, h)):
                lo = mid
            else:
                hi = mid
        rgb = lch_to_lin(L, lo, h)
    return tuple(min(max(c, 0.0), 1.0) for c in rgb)


def to_hex(rgb):
    def enc(c):
        v = 12.92 * c if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055
        return int(round(min(max(v, 0.0), 1.0) * 255))
    return "#%02x%02x%02x" % tuple(enc(c) for c in rgb)


def luminance(rgb):
    return 0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2]


def contrast(a, b):
    la, lb = luminance(a), luminance(b)
    if la < lb:
        la, lb = lb, la
    return (la + 0.05) / (lb + 0.05)


def ensure_contrast(L, C, h, against, ratio):
    """Éclaircit (thème sombre) jusqu'au contraste demandé."""
    ratio += 0.05  # marge pour l'arrondi en #rrggbb
    rgb = lch(L, C, h)
    while contrast(rgb, against) < ratio and L < 0.99:
        L += 0.01
        rgb = lch(L, C, h)
    return rgb


def hdist(a, b):
    d = abs(a - b) % 360
    return 360 - d if d > 180 else d


def wrap(h):
    return h % 360


def clamp(x, a, b):
    return a if x < a else (b if x > b else x)

# ---------------------------------------------------------------- lecture PPM


def read_ppm(data):
    tokens, pos = [], 0
    while len(tokens) < 4:
        while data[pos:pos + 1].isspace():
            pos += 1
        if data[pos:pos + 1] == b"#":
            pos = data.index(b"\n", pos) + 1
            continue
        start = pos
        while pos < len(data) and not data[pos:pos + 1].isspace():
            pos += 1
        if pos >= len(data):
            raise ValueError("en-tête PPM tronqué")
        tokens.append(data[start:pos])
    if tokens[0] != b"P6" or int(tokens[3]) != 255:
        raise ValueError("PPM P6 8 bits attendu")
    w, h = int(tokens[1]), int(tokens[2])
    return data[pos + 1:pos + 1 + w * h * 3]

# ---------------------------------------------------------------- analyse


def clusters_from_pixels(px):
    # 1. cases RGB 4 bits (moyenne réelle conservée par case)
    bins = {}
    for i in range(0, len(px) - 2, 3):
        r, g, b = px[i], px[i + 1], px[i + 2]
        k = (r >> 4) << 8 | (g >> 4) << 4 | (b >> 4)
        e = bins.get(k)
        if e is None:
            bins[k] = [1, r, g, b]
        else:
            e[0] += 1; e[1] += r; e[2] += g; e[3] += b
    total = sum(e[0] for e in bins.values())
    pts = []
    for n, r, g, b in bins.values():
        lab = lin_to_oklab(LIN[round(r / n)], LIN[round(g / n)], LIN[round(b / n)])
        pts.append((lab[0], lab[1], lab[2], n / total))

    # 2. k-means pondéré, init déterministe (point le plus lourd, puis le plus éloigné pondéré)
    K = min(12, len(pts))
    pts.sort(key=lambda p: -p[3])
    cents = [pts[0][:3]]
    dmin = [float("inf")] * len(pts)
    while len(cents) < K:
        c = cents[-1]
        best, bi = -1.0, 0
        for i, p in enumerate(pts):
            d = (p[0] - c[0]) ** 2 + (p[1] - c[1]) ** 2 + (p[2] - c[2]) ** 2
            if d < dmin[i]:
                dmin[i] = d
            s = dmin[i] * math.sqrt(p[3])
            if s > best:
                best, bi = s, i
        if best <= 0:
            break
        cents.append(pts[bi][:3])

    for _ in range(10):
        acc = [[0.0, 0.0, 0.0, 0.0] for _ in cents]
        for p in pts:
            bj, bd = 0, float("inf")
            for j, c in enumerate(cents):
                d = (p[0] - c[0]) ** 2 + (p[1] - c[1]) ** 2 + (p[2] - c[2]) ** 2
                if d < bd:
                    bd, bj = d, j
            a = acc[bj]
            a[0] += p[0] * p[3]; a[1] += p[1] * p[3]; a[2] += p[2] * p[3]; a[3] += p[3]
        moved = 0.0
        new = []
        for c, a in zip(cents, acc):
            if a[3] > 0:
                n = (a[0] / a[3], a[1] / a[3], a[2] / a[3])
                moved += abs(n[0] - c[0]) + abs(n[1] - c[1]) + abs(n[2] - c[2])
                new.append(n)
            else:
                new.append(c)
        cents = new
        if moved < 1e-4:
            break

    out = []
    for c, a in zip(cents, acc):
        if a[3] <= 0:
            continue
        L, A, B = c
        out.append({"L": L, "C": math.hypot(A, B), "h": wrap(math.degrees(math.atan2(B, A))), "w": a[3]})
    return out


def families(clusters):
    """Score par famille de teintes : chaque couleur chromatique vote pour les teintes proches."""
    chrom = [c for c in clusters if c["C"] >= 0.03]
    for c in chrom:
        # confiance : maximale entre L 0.45 et 0.85, faible aux extrêmes
        conf = clamp(min((c["L"] - 0.18) / 0.27, (0.98 - c["L"]) / 0.13), 0.0, 1.0)
        c["s"] = min(c["C"], 0.25) * c["w"] ** 0.5 * conf
    fams = []
    for c in sorted(chrom, key=lambda c: -c["s"]):
        if c["s"] <= 0:
            continue
        members = [m for m in chrom if hdist(m["h"], c["h"]) <= 22 and m["s"] > 0]
        sw = sum(m["s"] for m in members)
        x = sum(m["s"] * math.cos(math.radians(m["h"])) for m in members)
        y = sum(m["s"] * math.sin(math.radians(m["h"])) for m in members)
        # chroma représentatif : le plus vif de la famille, tempéré par la moyenne
        # Une pointe de saturation ne doit pas recolorer toute une famille pastel.
        peak = max(m["s"] for m in members)
        cmax = max(m["C"] for m in members if m["s"] >= peak * 0.15)
        cavg = sum(m["C"] * m["s"] for m in members) / sw
        fams.append({"h": wrap(math.degrees(math.atan2(y, x))), "score": sw, "C": 0.6 * cmax + 0.4 * cavg})
    fams.sort(key=lambda f: -f["score"])
    return fams


def build(clusters, choice=0):
    fams = families(clusters)
    total_chroma = sum(c["C"] * c["w"] for c in clusters)  # chroma moyen de l'image
    # Un sujet coloré sur une photo grise mérite un accent, un pixel isolé non.
    vivid_area = sum(c["w"] for c in clusters if c["C"] >= 0.08)
    mono = not fams or fams[0]["score"] < 0.012 or (total_chroma < 0.012 and vivid_area < 0.025)

    if mono:
        # (quasi) noir et blanc : on garde la légère dominante de l'image, en accents sobres
        x = sum(c["w"] * c["C"] * math.cos(math.radians(c["h"])) for c in clusters)
        y = sum(c["w"] * c["C"] * math.sin(math.radians(c["h"])) for c in clusters)
        h1 = wrap(math.degrees(math.atan2(y, x))) if math.hypot(x, y) > 0.002 else 250.0
        accents = [(h1, 0.06), (wrap(h1 + 40), 0.055), (wrap(h1 - 40), 0.055)]
        bg_h, bg_c = h1, 0.008
    else:
        picked = [fams[0]]
        for f in fams[1:]:
            if len(picked) == 3:
                break
            if f["score"] >= (0.18 if len(picked) == 1 else 0.12) * fams[0]["score"] and \
                    all(hdist(f["h"], p["h"]) >= 38 for p in picked):
                picked.append(f)
        h1, c1 = picked[0]["h"], picked[0]["C"]
        accents = [(f["h"], f["C"]) for f in picked]
        # teintes manquantes : analogues d'abord, complémentaire décalée en dernier recours
        for cand in (h1 + 45, h1 - 45, h1 + 90, h1 - 90, h1 + 160):
            if len(accents) == 3:
                break
            cand = wrap(cand)
            if all(hdist(cand, a[0]) >= 38 for a in accents):
                accents.append((cand, c1 * 0.9))
        # fond : teinte de la couleur chromatique qui occupe le plus de place
        big = max((c for c in clusters if c["C"] >= 0.025), key=lambda c: c["w"] * min(c["C"], 0.08), default=None)
        bg_h = big["h"] if big else h1
        bg_c = clamp(0.010 + 0.30 * total_chroma, 0.012, 0.032)

    surf = [lch(0.175, bg_c, bg_h), lch(0.205, bg_c * 1.05, bg_h),
            lch(0.255, bg_c * 1.15, bg_h), lch(0.310, bg_c * 1.25, bg_h)]
    top = surf[3]

    acc_out = []
    for (h, C), L in zip(accents, (0.76, 0.80, 0.78)):
        # chroma de l'image conservé, borné : jamais terne, jamais criard
        C = clamp(C * 1.1, 0.06 if mono else 0.085, 0.165)
        acc_out.append(ensure_contrast(L, C, h, top, 4.5))

    # Conserver les pastilles dans le même ordre quel que soit le choix.
    choices = [to_hex(rgb) for rgb in acc_out]
    acc_out[0], acc_out[choice] = acc_out[choice], acc_out[0]
    h1 = accents[choice][0]
    text = ensure_contrast(0.95, 0.012 if mono else 0.018, h1, top, 7.0)
    text_dim = ensure_contrast(0.76, 0.012 if mono else 0.035, h1, top, 4.5)

    def harmonize(h, L, C):
        d = (h1 - h + 540) % 360 - 180          # écart signé vers l'accent
        h2 = wrap(h + clamp(d * 0.2, -8, 8))  # léger rapprochement, identité préservée
        return ensure_contrast(L, C, h2, top, 4.5)

    return {
        "bg": to_hex(surf[0]),
        "bgAlt": to_hex(surf[1]),
        "surface": to_hex(surf[2]),
        "surfaceHi": to_hex(surf[3]),
        "accentChoices": choices,
        "accentIndex": choice,
        "accent": to_hex(acc_out[0]),
        "accent2": to_hex(acc_out[1]),
        "accent3": to_hex(acc_out[2]),
        "text": to_hex(text),
        "textDim": to_hex(text_dim),
        "danger": to_hex(harmonize(27, 0.70, 0.19)),
        "success": to_hex(harmonize(152, 0.82, 0.14)),
        "warning": to_hex(harmonize(75, 0.84, 0.14)),
        "radius": 18,
        "opacity": 0.82,
    }


def main():
    data = sys.stdin.buffer.read()
    px = read_ppm(data)
    if len(px) < 3:
        raise ValueError("image vide")
    choice = int(sys.argv[1]) if len(sys.argv) > 1 else 0
    if choice not in (0, 1, 2):
        raise ValueError("indice de couleur invalide")
    json.dump(build(clusters_from_pixels(px), choice), sys.stdout, indent=2)
    sys.stdout.write("\n")


if __name__ == "__main__":
    try:
        main()
    except Exception as e:  # l'appelant garde le thème précédent
        print("extract-theme: %s" % e, file=sys.stderr)
        sys.exit(1)
