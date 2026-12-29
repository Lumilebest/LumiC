#!/bin/sh
# Pré-téléchargement des mises à jour des dépôts, SANS root et SANS rien
# installer (même principe que GNOME Logiciels / Discover / pamac : les
# paquets arrivent en arrière-plan, l'installation devient quasi immédiate).
#   usage : prefetch-updates.sh [force]
# - base de sync : celle de checkupdates (temporaire, déjà à jour après une
#   vérification) -> /var/lib/pacman n'est jamais touché
# - cache : ~/.cache/lumishell/pkg (le cache système n'est pas inscriptible
#   sans root) ; pacman y vérifie déjà l'intégrité des paquets. Ils sont
#   copiés dans /var/cache/pacman/pkg au lancement de la vraie mise à jour
#   (update-session.sh), et pacman revérifie leurs signatures à l'installation.
# - déjà présents dans /var/cache/pacman/pkg : ignorés (2e --cachedir)
# - basse priorité CPU / disque (nice + ionice)
# Codes de sortie : 0 ok · 10 connexion limitée (sans "force") · 11 rien à faire
#                   · 12 outils manquants · autre = échec pacman

db="${CHECKUPDATES_DB:-${XDG_CACHE_HOME:-$HOME/.cache}/lumishell/checkup-db}"   # comme check-updates.sh
pre="${XDG_CACHE_HOME:-$HOME/.cache}/lumishell/pkg"

command -v fakeroot >/dev/null 2>&1 || exit 12
[ -d "$db/sync" ] || exit 11

# connexion limitée (partage mobile…) : NetworkManager Metered = 1 (oui) ou 3 (devine oui)
if [ "$1" != force ] && command -v busctl >/dev/null 2>&1; then
  m=$(busctl get-property org.freedesktop.NetworkManager /org/freedesktop/NetworkManager \
        org.freedesktop.NetworkManager Metered 2>/dev/null | awk '{print $2}')
  case "$m" in 1|3) exit 10 ;; esac
fi

mkdir -p "$pre" || exit 12
# un seul téléchargement : pacman hérite du verrou et le garde si Quickshell se recharge
exec 8>"${pre%/pkg}/prefetch.lock"
flock -n 8 || exit 11
lo=""
command -v ionice >/dev/null 2>&1 && lo="ionice -c3"
# shellcheck disable=SC2086
LC_ALL=C nice -n 19 $lo fakeroot -- pacman -Swu --noconfirm --noprogressbar \
  --dbpath "$db" --cachedir "$pre" --cachedir /var/cache/pacman/pkg \
  --logfile /dev/null --disable-sandbox-filesystem >"${pre%/pkg}/prefetch.log" 2>&1
rc=$?
# pacman laisse des dossiers download-XXXX vides
find "$pre" -mindepth 1 -maxdepth 1 -type d -name 'download-*' -empty -delete 2>/dev/null
exit $rc
