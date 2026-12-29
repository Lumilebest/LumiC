#!/bin/sh
# Supprime les paquets orphelins APRÈS affichage de la liste et confirmation (défaut : non).
# -Rs (et non -Rns) : on garde les fichiers de configuration au cas où.
o=$(pacman -Qdtq 2>/dev/null)
if [ -z "$o" ]; then echo "Aucun paquet orphelin."; exit 0; fi
echo "Paquets orphelins :"
echo "$o" | sed 's/^/  - /'
echo
printf 'Supprimer ces paquets ? [o/N] '
read -r a
case "$a" in
  # shellcheck disable=SC2086 — un nom par mot, voulu
  o|O|y|Y|oui|OUI|yes) sudo pacman -Rs $o ;;
  *) echo "Annulé." ;;
esac
