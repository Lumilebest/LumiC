#!/bin/bash

# ============================================================
# Arch Linux - Export des paquets installés vers paquet.txt
# ============================================================
# Usage : ./export-paquet.sh [fichier_de_sortie]
# Par défaut, écrit paquet.txt à côté du script.
#
# On exporte les paquets installés EXPLICITEMENT (pas les
# dépendances, pacman les réinstallera tout seul), séparés en :
#   - paquets des dépôts officiels
#   - paquets AUR / étrangers (yay, paru, ...), notés aur:<nom>
#   - applications Flatpak de Flathub, notées flatpak:<ID>
#     (ex : flatpak:com.spotify.Client)
#
# La liste est commune au PC fixe et au portable : une ligne déjà
# présente mais absente de cette machine est gardée et signalée. Pour
# la retirer, efface-la à la main.
# ============================================================

set -uo pipefail
export LC_ALL=C # même ordre de tri partout, sinon git voit des différences

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# realpath : si la sortie est un lien, écrit dans le fichier visé
OUTPUT_FILE="$(realpath -m -- "${1:-$SCRIPT_DIR/paquet.txt}")"

if ! command -v pacman &>/dev/null && command -v rpm-ostree &>/dev/null; then
    echo "Sur Bazzite, la liste bazzite/paquet-bazzite.txt se modifie à la main." >&2
    echo "Paquets ajoutés à ce système : rpm-ostree status ; brew leaves ; flatpak list --app" >&2
    exit 1
fi

if ! command -v pacman &>/dev/null; then
    echo "✗ pacman est introuvable : ce script est prévu pour Arch Linux." >&2
    exit 1
fi

REPO_LIST="$(pacman -Qqen)"
if [[ -z "$REPO_LIST" ]]; then
    echo "✗ pacman ne liste aucun paquet : $OUTPUT_FILE n'est pas modifié." >&2
    exit 1
fi
mapfile -t REPO_PACKAGES < <(sort -u <<< "$REPO_LIST")
mapfile -t AUR_PACKAGES  < <(pacman -Qqem | sort -u | sed 's/^/aur:/')

# Seules les applications sont listées : flatpak réinstalle les
# runtimes tout seul. download.sh ne connaît que le dépôt Flathub.
FLATPAK_APPS=()
FLATPAK_OTHER=()
if command -v flatpak &>/dev/null; then
    if ! FLATPAK_LIST="$(flatpak list --app --columns=application,origin)"; then
        echo "✗ Impossible de lister les applications Flatpak : $OUTPUT_FILE n'est pas modifié." >&2
        exit 1
    fi
    mapfile -t FLATPAK_APPS  < <(awk -F '\t' '$1 != "" && $2 == "flathub" { print "flatpak:" $1 }' <<< "$FLATPAK_LIST" | sort -u)
    mapfile -t FLATPAK_OTHER < <(awk -F '\t' '$1 != "" && $2 != "flathub" { print $1 " (" $2 ")" }' <<< "$FLATPAK_LIST" | sort -u)
fi

# Lignes de l'ancienne liste sans équivalent ici, comparées sans "aur:"
KEPT=()
if [[ -f "$OUTPUT_FILE" ]]; then
    mapfile -t KEPT < <(
        printf '%s\n' "${REPO_PACKAGES[@]}" "${AUR_PACKAGES[@]}" "${FLATPAK_APPS[@]}" \
            | awk '
                { name = $1; sub(/^aur:/, "", name) }
                NR == FNR { here[name] = 1; next }
                /^[[:space:]]*(#|$)/ || (name in here) { next }
                { print $1 }
            ' - "$OUTPUT_FILE" | sort -u
    )
fi
for entry in "${KEPT[@]}"; do
    case "$entry" in
        aur:*)     AUR_PACKAGES+=("$entry") ;;
        flatpak:*) FLATPAK_APPS+=("$entry") ;;
        *)         REPO_PACKAGES+=("$entry") ;;
    esac
done
if [[ ${#KEPT[@]} -gt 0 ]]; then
    mapfile -t REPO_PACKAGES < <(printf '%s\n' "${REPO_PACKAGES[@]}" | sort -u)
    mapfile -t AUR_PACKAGES  < <(printf '%s\n' "${AUR_PACKAGES[@]}" | sed '/^$/d' | sort -u)
    mapfile -t FLATPAK_APPS  < <(printf '%s\n' "${FLATPAK_APPS[@]}" | sed '/^$/d' | sort -u)
fi

TMP_FILE="$(mktemp "${OUTPUT_FILE}.XXXXXX")" || exit 1
trap 'rm -f "$TMP_FILE"' EXIT

{
    echo "# ============================================================"
    echo "# Liste des paquets - générée le $(date '+%Y-%m-%d %H:%M')"
    echo "# Machine : $(uname -n)"
    echo "# Une ligne = un paquet. Les lignes vides et # sont ignorées."
    echo "# ============================================================"
    echo
    echo "# ---------- Dépôts officiels (${#REPO_PACKAGES[@]}) ----------"
    if [[ ${#REPO_PACKAGES[@]} -gt 0 ]]; then
        printf '%s\n' "${REPO_PACKAGES[@]}"
    fi
    echo
    echo "# ---------- AUR / paquets étrangers (${#AUR_PACKAGES[@]}) ----------"
    if [[ ${#AUR_PACKAGES[@]} -gt 0 ]]; then
        printf '%s\n' "${AUR_PACKAGES[@]}"
    fi
    echo
    echo "# ---------- Flatpak / Flathub (${#FLATPAK_APPS[@]}) ----------"
    if [[ ${#FLATPAK_APPS[@]} -gt 0 ]]; then
        printf '%s\n' "${FLATPAK_APPS[@]}"
    fi
} > "$TMP_FILE"

# Écriture atomique : un échec en cours de route ne tronque pas paquet.txt.
chmod 644 "$TMP_FILE" && mv -f "$TMP_FILE" "$OUTPUT_FILE" || exit 1

echo "✓ $(( ${#REPO_PACKAGES[@]} + ${#AUR_PACKAGES[@]} + ${#FLATPAK_APPS[@]} )) paquets écrits dans : $OUTPUT_FILE"
echo "  - dépôts officiels : ${#REPO_PACKAGES[@]}"
echo "  - AUR / étrangers  : ${#AUR_PACKAGES[@]}"
echo "  - Flatpak          : ${#FLATPAK_APPS[@]}"

if [[ ${#FLATPAK_OTHER[@]} -gt 0 ]]; then
    echo "! Applications Flatpak hors Flathub, non exportées :" >&2
    printf '  - %s\n' "${FLATPAK_OTHER[@]}" >&2
fi

if [[ ${#KEPT[@]} -gt 0 ]]; then
    echo "! Gardés dans la liste, mais pas installés explicitement ici : ${#KEPT[@]}"
    printf '  - %s\n' "${KEPT[@]}"
fi
