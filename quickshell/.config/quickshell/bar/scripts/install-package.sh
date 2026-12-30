#!/bin/sh
# Installe un paquet des dépôts ou de l'AUR (services/PkgSearch.qml).
#   usage : install-package.sh <pacman|paru|yay> <paquet>
# Base déjà synchronisée mais système pas à jour (mise à jour refusée à la
# confirmation) : un simple -S mélangerait paquets neufs et anciennes
# bibliothèques. Le paquet est alors installé avec la mise à jour complète.
pkg=$2
case "$1" in
  pacman)   set -- sudo pacman ;;
  paru|yay) set -- "$1" ;;
  *) echo "installeur inconnu : $1" >&2; exit 2 ;;
esac
[ -n "$pkg" ] || { echo "paquet manquant" >&2; exit 2; }
op=-S
if LC_ALL=C pacman -Qu 2>/dev/null | grep -qv '\[ignored\]'; then
  op=-Syu
  echo "⚠ Des mises à jour sont en attente : installées en même temps, pour ne pas mélanger les versions."
fi
echo "\$ $* $op --needed $pkg"
echo
"$@" "$op" --needed "$pkg"
rc=$?
# Base de pacman trop ancienne : le miroir n'a plus cette version (erreur 404).
# La base de checkupdates, plus récente, dit si le système est en retard.
db="${CHECKUPDATES_DB:-${XDG_CACHE_HOME:-$HOME/.cache}/lumishell/checkup-db}"
if [ "$rc" -ne 0 ] && [ "$op" = -S ] && [ -d "$db/sync" ] \
   && LC_ALL=C pacman -Qu --dbpath "$db" 2>/dev/null | grep -qv '\[ignored\]'; then
  echo
  echo "Si l'erreur est un téléchargement introuvable (404), c'est que le système n'est pas à jour."
  printf 'Réessayer avec la mise à jour complète ? [o/N] '
  read -r a
  case "$a" in o|O|y|Y|oui|OUI|yes) "$@" -Syu --needed "$pkg"; rc=$? ;; esac
fi
exit "$rc"
