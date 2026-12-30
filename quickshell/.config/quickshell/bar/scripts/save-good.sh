#!/bin/bash
# Copie de secours du shell : la dernière version qui a tourné (shell.qml).
#   usage : save-good.sh <dossier du shell> <copie>
# Les imports « qs.x » désignent toujours la version actuelle : dans la copie, ils
# deviennent des chemins relatifs, avec un qmldir par dossier. Scripts, sons et
# shaders ne sont pas copiés : ils ne peuvent pas empêcher le chargement.
set -eu
src=$1 dst=$2 new="$2.new"
mkdir -p "$(dirname "$dst")"
exec 9>"$dst.lock"
flock -n 9 || exit 0
rm -rf -- "$new"
mkdir "$new"
cd "$src"
find main components modules services ui -name '*.qml' | while read -r f; do
  mkdir -p "$new/${f%/*}"
  up=$(printf '%s' "${f%/*}/" | sed 's|[^/]*/|../|g')
  # import qs.a.b [as X] -> import "../a/b" [as X]
  awk -v up="$up" '/^import qs\./ { p = $2; sub(/^qs\./, "", p); gsub(/\./, "/", p); $2 = "\"" up p "\"" } { print }' "$f" >"$new/$f"
done
find "$new" -type d | while read -r d; do
  for f in "$d"/*.qml; do
    [ -e "$f" ] || continue
    n=${f##*/}; s=
    grep -q '^pragma Singleton' "$f" && s="singleton "
    printf '%s%s %s\n' "$s" "${n%.qml}" "$n"
  done >"$d/qmldir"
done
# parts/ : modules avec leurs imports d'origine, pour en remplacer un seul par son
# ancienne version au milieu du shell actuel (services/Parts.qml)
mkdir "$new/parts"
cp -r modules "$new/parts/"
if diff -rq "$new" "$dst" >/dev/null 2>&1; then rm -rf -- "$new"; exit 0; fi
rm -rf -- "$dst.old"
[ ! -e "$dst" ] || mv -- "$dst" "$dst.old"
mv -- "$new" "$dst"
rm -rf -- "$dst.old"
