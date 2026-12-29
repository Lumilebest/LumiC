#!/bin/bash
# Aperçu de l'écran de connexion dans une fenêtre, sans rien installer.
# La connexion n'y fonctionne pas (mode test de SDDM). Super+C pour fermer.
set -euo pipefail
here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cp -r "$here/lumishell" "$tmp/theme"
mkdir "$tmp/data"
LUMISHELL_SDDM_DIR="$tmp/data" "$here/sync-now.sh"
printf '\ndataDir="%s"\npreview=true\n' "$tmp/data" >> "$tmp/theme/theme.conf"
sddm-greeter-qt6 --test-mode --theme "$tmp/theme"
