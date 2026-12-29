#!/bin/sh
# Pousse palette, fond d'écran et réglages (config/sddm.conf) vers l'écran
# de connexion. SDDM ne peut pas lire $HOME : tout est recopié dans trois
# fichiers créés par sddm/install.sh et appartenant à l'utilisateur, donc
# sans sudo ici. Leur dossier est à root : on les réécrit sur place, sans
# les remplacer. Sans eux (thème non installé), ne fait rien.
#
# Usage : sddm-sync.sh <palette.json> [fond d'écran] [top|bottom]
set -eu
umask 022

dest="${LUMISHELL_SDDM_DIR:-/var/lib/lumishell-sddm}"
[ -d "$dest" ] || exit 0
for f in theme.conf.user wallpaper.jpg wallpaper.key; do
    # dossier inscriptible : aperçu (preview.sh) ou ancienne installation
    [ -e "$dest/$f" ] || [ ! -w "$dest" ] || : > "$dest/$f"
    [ -f "$dest/$f" ] && [ -w "$dest/$f" ] || exit 0
done
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

here=$(cd "$(dirname "$0")" && pwd)
conf="${LUMISHELL_SDDM_CONF:-$here/../config/sddm.conf}"
palette="${1:-}"
wall="${2:-}"
bar="${3:-top}"

# réglage "wallpaper" : prioritaire sur le fond courant
own=$(sed -n 's/^[[:space:]]*wallpaper[[:space:]]*=[[:space:]]*//p' "$conf" 2>/dev/null | tail -n1 | sed 's/[[:space:]]*$//')
case "$own" in
    "") ;;
    "~/"*) wall="$HOME/${own#"~/"}" ;;
    *) wall="$own" ;;
esac

# Le fond n'est recodé (JPEG, 3840 px de large au plus) que s'il a changé
if [ -n "$wall" ] && [ -f "$wall" ]; then
    key="$wall|$(stat -Lc '%Y|%s' "$wall")"
    if [ ! -s "$dest/wallpaper.jpg" ] || [ "$(cat "$dest/wallpaper.key" 2>/dev/null)" != "$key" ]; then
        tmp="$work/wallpaper.jpg"
        if vips thumbnail "$wall" "$tmp[Q=92]" 3840 --size down 2>/dev/null \
           || magick "${wall}[0]" -resize '3840x>' -quality 92 "$tmp" 2>/dev/null; then
            : > "$dest/wallpaper.key"   # interrompu ici : à refaire la fois d'après
            cat "$tmp" > "$dest/wallpaper.jpg"
            printf '%s\n' "$key" > "$dest/wallpaper.key"
        else
            echo "sddm-sync : fond illisible ($wall)" >&2
        fi
    fi
elif [ -n "$own" ]; then
    echo "sddm-sync : fond introuvable ($wall)" >&2
fi

python3 -I - "$conf" "$palette" "$dest" "$bar" "$here/../config/theme.json" <<'PY'
import json, os, re, sys
conf, palette, dest, bar, static = sys.argv[1:]
target = os.path.join(dest, "theme.conf.user")
out = {}
# palette absente (thème dynamique pas encore extrait) ou en cours d'écriture :
# celle du thème fixe, et à défaut on garde ce qui est en place
for path in (palette, static):
    try:
        with open(path, encoding="utf-8") as f:
            out = {k: str(v) for k, v in json.load(f).items()
                   if k not in ("radius", "opacity") and re.fullmatch(r"[A-Za-z0-9]+", k)}
        break
    except FileNotFoundError:
        continue
    except (OSError, ValueError, AttributeError):
        print("sddm-sync : palette illisible (%s)" % path, file=sys.stderr)
if not out and os.path.getsize(target) > 0:
    sys.exit("sddm-sync : aucune palette, réglages inchangés")
try:
    with open(conf, encoding="utf-8") as f:
        for line in f:
            m = re.match(r"\s*([A-Za-z0-9]+)\s*=\s*(.*?)\s*$", line)
            if m and m[2] and m[1] not in ("wallpaper", "wallpaperFile"):
                out[m[1]] = m[2]
except OSError:
    pass
if out.get("barPosition", "auto") == "auto":
    out["barPosition"] = bar
image = os.path.join(dest, "wallpaper.jpg")
if os.path.getsize(image) > 0:
    out["wallpaperFile"] = "file://" + image
esc = lambda v: v.replace("\\", "\\\\").replace('"', '\\"').replace("\r", " ").replace("\n", " ")
text = "# Généré par sddm-sync.sh, ne pas modifier (voir config/sddm.conf)\n[General]\n"
text += "".join('%s="%s"\n' % (k, esc(v)) for k, v in out.items())
with open(target, "w", encoding="utf-8") as f:
    f.write(text)
PY
