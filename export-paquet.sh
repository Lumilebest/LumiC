#!/bin/bash

# ============================================================
# Arch Linux - Ajoute les nouveaux paquets à paquet-optionnel.txt
# ============================================================
# Usage : ./export-paquet.sh [--liste]
#   --liste : montre ce qui serait ajouté, sans rien écrire
#
# Prend les paquets installés EXPLICITEMENT (pas les dépendances, pacman les
# réinstallera tout seul) et les applications Flatpak de Flathub. Ceux qui ne
# sont dans aucune liste vont à la fin, dans le groupe [divers] : à toi de les
# déplacer dans le bon groupe, ou dans paquet.txt si le shell en a besoin.
#
# Les paquets liés au matériel sont laissés de côté : c'est materiel.sh qui
# les choisit sur chaque machine. Rien n'est retiré des listes.
# ============================================================

set -uo pipefail
export LC_ALL=C # même ordre de tri partout, sinon git voit des différences

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REQUIRED_FILE="$SCRIPT_DIR/paquet.txt"
OPTIONAL_FILE="$SCRIPT_DIR/paquet-optionnel.txt"

case "${1:-}" in
    ""|--liste) ;;
    *) echo "Usage : ./export-paquet.sh [--liste]" >&2; exit 2 ;;
esac

if ! command -v pacman &>/dev/null; then
    echo "✗ pacman est introuvable : ce script est prévu pour Arch Linux." >&2
    exit 1
fi
for file in "$REQUIRED_FILE" "$OPTIONAL_FILE"; do
    [[ -f "$file" ]] || { echo "✗ Fichier introuvable : $file" >&2; exit 1; }
done

INSTALLED="$(pacman -Qqen)"
if [[ -z "$INSTALLED" ]]; then
    echo "✗ pacman ne liste aucun paquet : rien n'est modifié." >&2
    exit 1
fi
INSTALLED+=$'\n'"$(pacman -Qqem | sed 's/^/aur:/')"

# Seules les applications sont listées : flatpak réinstalle les
# runtimes tout seul. download.sh ne connaît que le dépôt Flathub.
if command -v flatpak &>/dev/null; then
    if ! FLATPAK_LIST="$(flatpak list --app --columns=application,origin)"; then
        echo "✗ Impossible de lister les applications Flatpak : rien n'est modifié." >&2
        exit 1
    fi
    INSTALLED+=$'\n'"$(awk -F '\t' '$1 != "" && $2 == "flathub" { print "flatpak:" $1 }' <<< "$FLATPAK_LIST")"
    OTHER="$(awk -F '\t' '$1 != "" && $2 != "flathub" { print "  - " $1 " (" $2 ")" }' <<< "$FLATPAK_LIST")"
    [[ -n "$OTHER" ]] && printf '! Applications Flatpak hors Flathub, non exportées :\n%s\n' "$OTHER" >&2
fi

# Absents des deux listes, comparés sans "aur:"
mapfile -t NEW < <(
    sort -u <<< "$INSTALLED" | "$SCRIPT_DIR/materiel.sh" --filtre | awk '
        { name = $1; sub(/^aur:/, "", name) }
        FILENAME != "-" { if ($0 !~ /^[[:space:]]*(#|\[|$)/) known[name] = 1; next }
        name != "" && !(name in known) { print $1 }
    ' "$REQUIRED_FILE" "$OPTIONAL_FILE" -
)

if [[ ${#NEW[@]} -eq 0 ]]; then
    echo "✓ Les listes sont à jour."
    exit 0
fi

echo "Absents des listes : ${#NEW[@]}"
printf '  - %s\n' "${NEW[@]}"
[[ "${1:-}" == --liste ]] && exit 0

# Écriture atomique : un échec en cours de route ne tronque pas la liste.
TMP_FILE="$(mktemp "$OPTIONAL_FILE.XXXXXX")" || exit 1
trap 'rm -f "$TMP_FILE"' EXIT
new_lines="$(printf '%s\n' "${NEW[@]}")"
NEW_LINES="$new_lines" awk '
    { print }
    $1 == "[divers]" { print ENVIRON["NEW_LINES"]; done = 1 }
    END { if (!done) print "\n[divers] Ajoutés par export-paquet.sh, à ranger\n" ENVIRON["NEW_LINES"] }
' "$OPTIONAL_FILE" > "$TMP_FILE" \
    && chmod 644 "$TMP_FILE" && mv -f "$TMP_FILE" "$OPTIONAL_FILE" || exit 1
echo "✓ Ajoutés au groupe [divers] de $OPTIONAL_FILE"
