#!/bin/sh
# Mise à jour complète : la commande donnée (dépôts + AUR), puis Flatpak même si
# elle échoue. Les deux sont indépendants : un paquet AUR cassé ne doit pas bloquer les applis.
#   usage : update-all.sh <commande…>      ex : update-all.sh paru -Syu
# Code de sortie : le premier échec.
"$@"; rc=$?
echo
[ "$rc" -eq 0 ] || echo "✖ Dépôts / AUR : échec (code $rc), détail ci-dessus. Flatpak continue."
echo "== Flatpak =="
flatpak update; f=$?
[ "$rc" -ne 0 ] || rc=$f
exit "$rc"
