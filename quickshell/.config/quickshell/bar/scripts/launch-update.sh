#!/bin/sh
# Lance une session de mise à jour dans un terminal, DÉTACHÉE de Quickshell.
# usage : launch-update.sh "<titre>" "<commande>" [upgrade|install|light]
#
# Pourquoi détaché : si Quickshell plante ou est relancé en pleine mise à jour
# (très probable quand Qt, mesa ou hyprland sont remplacés), un terminal enfant
# serait tué et pacman interrompu au milieu d'une transaction = système cassé.
# On met donc le terminal dans son propre scope systemd (sinon setsid), et on
# rend la main tout de suite (--fork) : sans ça le terminal garde le PID du
# Process QML, et Quickshell le tue en se rechargeant.

here=$(cd "$(dirname "$0")" && pwd)
title=${1:-Mise à jour}
cmd=$2
mode=${3:-upgrade}

[ -n "$cmd" ] || { echo "commande manquante" >&2; exit 2; }

t=""
# $TERMINAL peut contenir des options : seul le nom du programme sert
for c in "${TERMINAL%% *}" foot kitty alacritty ghostty konsole xterm; do
  [ -n "$c" ] && command -v "$c" >/dev/null 2>&1 && t=$c && break
done
if [ -z "$t" ]; then
  notify-send -a "Mises à jour" -u critical "Aucun terminal trouvé" \
    "Définis \$TERMINAL (foot, kitty, alacritty, ghostty, konsole ou xterm)." 2>/dev/null
  exit 127
fi

if command -v systemd-run >/dev/null 2>&1 \
   && systemd-run --user --scope --quiet --collect true >/dev/null 2>&1; then
  setsid --fork systemd-run --user --scope --quiet --collect \
    "$t" -e sh "$here/update-session.sh" "$cmd" "$title" "$mode" </dev/null >/dev/null 2>&1
else
  setsid --fork "$t" -e sh "$here/update-session.sh" "$cmd" "$title" "$mode" </dev/null >/dev/null 2>&1
fi
