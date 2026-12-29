#!/bin/sh
# Installe un paquet des dépôts ou de l'AUR (services/PkgSearch.qml).
#   usage : install-package.sh <pacman|paru|yay> <paquet>
# Base déjà synchronisée mais système pas à jour (mise à jour refusée à la
# confirmation) : un simple -S mélangerait paquets neufs et anciennes
# bibliothèques. Le paquet est alors installé avec la mise à jour complète.
case "$1" in brew|cask|rpm-ostree) exec sh "$(dirname "$0")/pkg-ostree.sh" install "$1" "$2" ;; esac   # Bazzite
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
exec "$@" "$op" --needed "$pkg"
