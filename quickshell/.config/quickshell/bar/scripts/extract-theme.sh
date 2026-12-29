#!/bin/sh
# Extrait une palette d'un fond d'écran et écrit un thème LumiShell
# complet en JSON sur stdout.
#
# 1. décodage en miniature 128 px : vips (shrink-on-load, le plus
#    rapide et le plus léger), repli sur ImageMagick ;
# 2. analyse perceptuelle OKLab / OKLCH : extract-theme.py (k-means,
#    familles de teintes, contrastes WCAG garantis — détails en tête
#    du fichier Python, bibliothèque standard uniquement) ;
# 3. cache : le résultat est gardé par (chemin, date, taille, version
#    de l'algorithme) dans ~/.cache/lumishell/palettes — un fond déjà vu
#    (diaporama, retour à un ancien fond) coûte ~0 ms.
#
# Usage : extract-theme.sh /chemin/vers/wallpaper.jpg [0|1|2]
# Sortie : JSON {bg,bgAlt,surface,surfaceHi,accent,accent2,accent3,text,
#          textDim,danger,success,warning,radius,opacity}
# Code != 0 si l'image est illisible ou aucun décodeur : l'appelant
# (DynamicTheme.qml) garde alors le thème précédent.

set -eu

img="${1:-}"
[ -n "$img" ] && [ -f "$img" ] || { echo "usage: extract-theme.sh <image>" >&2; exit 1; }

choice="${2:-0}"
here=$(dirname "$0")
py="$here/extract-theme.py"
cache="${XDG_CACHE_HOME:-$HOME/.cache}/lumishell/palettes"

key=$(printf '%s|%s|%s|%s' "$choice" "$img" "$(stat -Lc '%Y|%s' "$img")" "$(stat -c '%Y' "$py" "$0" | tr '\n' '|')" | md5sum | cut -c1-32)
if [ -s "$cache/$key.json" ]; then
    cat "$cache/$key.json"
    exit 0
fi

tmp=$(mktemp "${XDG_RUNTIME_DIR:-/tmp}/lumishell-extract-XXXXXX.ppm")
trap 'rm -f "$tmp"' EXIT
trap 'exit 1' INT TERM

if command -v vips >/dev/null 2>&1 && vips thumbnail "$img" "$tmp" 128 2>/dev/null; then
    :
elif command -v magick >/dev/null 2>&1; then
    magick -define jpeg:size=256x256 "${img}[0]" -background black -alpha remove -resize 128x128 -depth 8 "ppm:$tmp" 2>/dev/null
elif command -v convert >/dev/null 2>&1; then
    convert -define jpeg:size=256x256 "${img}[0]" -background black -alpha remove -resize 128x128 -depth 8 "ppm:$tmp" 2>/dev/null
elif ! command -v vips >/dev/null 2>&1; then
    echo "ni vips (libvips) ni ImageMagick trouvés" >&2
    exit 1
fi
[ -s "$tmp" ] || { echo "image illisible : $img" >&2; exit 1; }

out=$(python3 -I "$py" "$choice" < "$tmp")
mkdir -p "$cache"
new=$(mktemp "$cache/$key.XXXXXX")   # nom unique : deux extractions simultanées ne se gênent pas
printf '%s\n' "$out" > "$new" && mv "$new" "$cache/$key.json"
printf '%s\n' "$out"
