#!/bin/sh
# Génère (une seule fois) les miniatures de la galerie de fonds d'écran
# et affiche « source<TAB>miniature » pour chaque image prête.
#
# La galerie charge ces JPEG de ~30 Ko au lieu de décoder à chaque
# ouverture des fonds 4K/5K complets (plusieurs dizaines de Mo de RAM et
# des centaines de ms de CPU par image). Une miniature est refaite si la
# source change ; génération en parallèle, vips de préférence
# (shrink-on-load), repli ImageMagick.
#
# Usage : wall-thumbs.sh <image>...
# Cache : ~/.cache/lumishell/wall-thumbs/<md5 du chemin, date et taille>.jpg

set -u
dir="${XDG_CACHE_HOME:-$HOME/.cache}/lumishell/wall-thumbs"
mkdir -p "$dir"

for src in "$@"; do
    printf '%s\0' "$src"
done | xargs -0 -r -P "$(nproc 2>/dev/null || echo 4)" -n 1 sh -c '
    dir=$1; src=$2
    th="$dir/$(printf "%s|%s" "$src" "$(stat -Lc "%Y|%s" "$src")" | md5sum | cut -c1-32).jpg"
    if [ -s "$th" ]; then
        touch -c "$th"   # encore utilisée : voir le ménage plus bas
    else
        tmp="$th.$$.tmp.jpg"
        if command -v vips >/dev/null 2>&1; then
            vips thumbnail "$src" "$tmp[Q=82,strip]" 360 --height 240 --crop centre 2>/dev/null
        fi
        if [ ! -s "$tmp" ] && command -v magick >/dev/null 2>&1; then
            magick -define jpeg:size=720x480 "${src}[0]" -thumbnail 360x240^ -gravity center -extent 360x240 -quality 82 "$tmp" 2>/dev/null
        fi
        [ -s "$tmp" ] && mv "$tmp" "$th" || { rm -f "$tmp"; exit 0; }
    fi
    printf "%s\t%s\n" "$src" "$th"
' _ "$dir" 2>/dev/null
# ménage : miniatures inutilisées depuis 90 jours (fonds supprimés ou modifiés)
find "$dir" -maxdepth 1 -name '*.jpg' -mtime +90 -delete 2>/dev/null
