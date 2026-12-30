#!/bin/bash

# ============================================================
# Arch Linux - Package installer (dépôts + AUR + Flatpak) + GNU Stow + SDDM
# ============================================================
#   ./download.sh                 demande quels paquets optionnels installer
#   ./download.sh --minimal       seulement les paquets obligatoires
#   ./download.sh --tout          tous les paquets optionnels
#   ./download.sh --groupes a,b   ces groupes-là (noms : paquet-optionnel.txt)
#   ./download.sh --sans-materiel ne touche ni aux pilotes ni au microcode
# ============================================================

set -uo pipefail

# ------------------------------------------------------------
# Configuration
# ------------------------------------------------------------

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PACKAGE_FILE="$SCRIPT_DIR/paquet.txt"
OPTIONAL_FILE="$SCRIPT_DIR/paquet-optionnel.txt"
STOW_TARGET="$HOME"
BACKUP_DIR="$HOME/.dotfiles-backup/$(date '+%Y%m%d-%H%M%S')"

# Compilation AUR sur tous les cœurs
export MAKEFLAGS="-j$(nproc)"

# ------------------------------------------------------------
# Couleurs
# ------------------------------------------------------------

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
RESET='\033[0m'

info()    { echo -e "${BLUE}==>${RESET} $1"; }
success() { echo -e "${GREEN}✓${RESET} $1"; }
warning() { echo -e "${YELLOW}!${RESET} $1"; }
error()   { echo -e "${RED}✗${RESET} $1"; }

section() {
    echo
    echo "============================================================"
    echo " $1"
    echo "============================================================"
    echo
}

confirm() {
    local answer
    read -r -p "$1 [o/N] " answer
    [[ "$answer" == [oOyY]* ]]
}

# ------------------------------------------------------------
# Vérifications
# ------------------------------------------------------------

usage() { sed -n '6,10s/^# \{0,1\}//p' "${BASH_SOURCE[0]}"; }

OPTIONAL_MODE=demander   # demander | tout | aucun | choix
OPTIONAL_CHOICE=""
WITH_HARDWARE=1

while [[ $# -gt 0 ]]; do
    case "$1" in
        --minimal)       OPTIONAL_MODE=aucun ;;
        --tout)          OPTIONAL_MODE=tout ;;
        --groupes)       OPTIONAL_MODE=choix; OPTIONAL_CHOICE="${2:-}"
                         [[ -n "$OPTIONAL_CHOICE" ]] || { usage; exit 2; }
                         shift ;;
        --sans-materiel) WITH_HARDWARE=0 ;;
        -h|--help)       usage; exit 0 ;;
        *)               error "Option inconnue : $1"; usage; exit 2 ;;
    esac
    shift
done

if [[ $EUID -eq 0 ]]; then
    error "Ne lance pas ce script en root (makepkg/yay et stow doivent tourner en utilisateur)."
    exit 1
fi

for command in pacman awk sudo comm; do
    if ! command -v "$command" &>/dev/null; then
        error "Commande manquante : $command"
        exit 1
    fi
done

for file in "$PACKAGE_FILE" "$OPTIONAL_FILE"; do
    if [[ ! -f "$file" ]]; then
        error "Fichier introuvable : $file"
        exit 1
    fi
done

# ------------------------------------------------------------
# Choix des paquets optionnels
# ------------------------------------------------------------
# Demandé avant tout le reste : la suite peut tourner sans surveillance.

GROUPS_ALL=()
declare -A GROUP_LABEL=()
while IFS=$'\t' read -r group label; do
    # Ces paquets n'existent que dans les dépôts CachyOS
    [[ "$group" == cachyos ]] && ! grep -q '^\[cachyos' /etc/pacman.conf && continue
    GROUPS_ALL+=("$group")
    GROUP_LABEL[$group]="$label"
done < <(sed -nE 's/^\[([a-z0-9-]+)\][[:space:]]*(.*)$/\1\t\2/p' "$OPTIONAL_FILE")

group_packages() {
    awk -v wanted="[$1]" '
        /^\[/ { on = ($1 == wanted); next }
        on && !/^[[:space:]]*(#|$)/ { print $1 }
    ' "$OPTIONAL_FILE"
}

# Remplit GROUPS_CHOSEN ; accepte des numéros et des noms, ou « tout »
choose_groups() {
    local item
    local -a items
    GROUPS_CHOSEN=()
    read -r -a items <<< "${1//,/ }"
    for item in "${items[@]}"; do
        if [[ "$item" == tout ]]; then
            GROUPS_CHOSEN=("${GROUPS_ALL[@]}")
            return 0
        elif [[ "$item" =~ ^[0-9]{1,3}$ ]] && (( 10#$item >= 1 && 10#$item <= ${#GROUPS_ALL[@]} )); then
            GROUPS_CHOSEN+=("${GROUPS_ALL[10#$item - 1]}")
        elif [[ -n "${GROUP_LABEL[$item]:-}" ]]; then
            GROUPS_CHOSEN+=("$item")
        else
            error "Groupe inconnu : $item"
            return 1
        fi
    done
}

if [[ "$OPTIONAL_MODE" == demander && ! -t 0 ]]; then
    warning "Pas de terminal pour choisir : aucun paquet optionnel (voir --tout, --groupes)."
    OPTIONAL_MODE=aucun
fi

GROUPS_CHOSEN=()
case "$OPTIONAL_MODE" in
    tout)  choose_groups tout ;;
    choix) choose_groups "$OPTIONAL_CHOICE" || exit 2 ;;
    demander)
        section "PAQUETS OPTIONNELS"
        echo "Les paquets obligatoires seront installés dans tous les cas."
        echo
        for i in "${!GROUPS_ALL[@]}"; do
            group="${GROUPS_ALL[i]}"
            count="$(group_packages "$group" | wc -l)"
            [[ $count -gt 0 ]] && printf '  %2d) %-15s %s (%d)\n' "$((i + 1))" "$group" "${GROUP_LABEL[$group]}" "$count"
        done
        echo
        while true; do
            read -r -p "Groupes à installer (ex : 1 3), « tout », ou Entrée pour aucun : " answer || answer=""
            choose_groups "$answer" && break
        done ;;
esac

# Steam, Wine et les paquets lib32 sont dans multilib, désactivé d'origine sur Arch
ENABLE_MULTILIB=0
OPTIONAL_LINES="$(for group in "${GROUPS_CHOSEN[@]}"; do group_packages "$group"; done)"
info "Paquets optionnels : ${GROUPS_CHOSEN[*]:-aucun}"

if grep -qE '^(steam|wine|lib32-.*)$' <<< "$OPTIONAL_LINES" \
   && ! pacman-conf --repo-list | grep -qx multilib; then
    if [[ ! -t 0 ]] || confirm "Steam et Wine demandent le dépôt multilib. L'activer ?"; then
        ENABLE_MULTILIB=1
    else
        warning "Sans multilib, ces paquets seront signalés introuvables."
    fi
fi

# Une mise à jour interrompue par manque de place peut empêcher le démarrage
free_gb="$(df -Pk / | awk 'NR == 2 { print int($4 / 1048576) }')"
need_gb=$(( 8 + 5 * ${#GROUPS_CHOSEN[@]} ))
if [[ "${free_gb:-0}" -lt 5 ]]; then
    error "Seulement ${free_gb:-0} Go libres sur / : libère de la place avant de continuer."
    exit 1
elif [[ "$free_gb" -lt "$need_gb" ]]; then
    warning "$free_gb Go libres sur /, environ $need_gb conseillés pour ce choix."
    if [[ -t 0 ]] && ! confirm "Continuer quand même ?"; then exit 1; fi
fi

# Demande le mot de passe une seule fois, puis garde sudo actif.
# Coupé pendant l'AUR : le code d'un PKGBUILD tourne dans ce terminal
# et pourrait sinon appeler sudo sans mot de passe.
SUDO_KEEPALIVE_PID=""
BUILD_DIR=""

sudo_keep() {
    sudo -v || return 1
    # Sortie fermée : sinon un « | tee » attendrait la fin du sleep
    while true; do sudo -n true; sleep 50; kill -0 "$$" || exit; done &>/dev/null &
    SUDO_KEEPALIVE_PID=$!
}

sudo_drop() {
    if [[ -n "$SUDO_KEEPALIVE_PID" ]]; then
        kill "$SUDO_KEEPALIVE_PID" 2>/dev/null
        wait "$SUDO_KEEPALIVE_PID" 2>/dev/null
        SUDO_KEEPALIVE_PID=""
    fi
    sudo -k
}

cleanup() {
    [[ -n "$SUDO_KEEPALIVE_PID" ]] && kill "$SUDO_KEEPALIVE_PID" 2>/dev/null
    [[ -n "$BUILD_DIR" ]] && rm -rf -- "$BUILD_DIR"
}
trap cleanup EXIT

info "Authentification sudo..."
sudo_keep || { error "sudo a échoué."; exit 1; }

# ------------------------------------------------------------
# Mise à jour du système (+ stow si absent)
# ------------------------------------------------------------
# -Syu et non -Sy : synchroniser sans mettre à jour provoque des
# mises à jour partielles, non supportées sur Arch.
# stow est ajouté à la même transaction s'il manque.

section "MISE À JOUR DU SYSTÈME"

if [[ $ENABLE_MULTILIB -eq 1 ]]; then
    # Seulement les lignes d'origine, commentées ; copie de l'ancien fichier gardée
    if sudo sed -i.avant-lumic '/^#[[:space:]]*\[multilib\]/,/^#[[:space:]]*Include/ s/^#[[:space:]]*//' /etc/pacman.conf \
       && pacman-conf --repo-list | grep -qx multilib; then
        success "Dépôt multilib activé."
    else
        warning "multilib n'a pas pu être activé : voir /etc/pacman.conf."
    fi
fi

BOOTSTRAP=()
if ! command -v stow &>/dev/null; then
    warning "stow n'est pas installé : il sera installé maintenant."
    BOOTSTRAP+=(stow)
fi

if ! sudo pacman -Syu --needed --noconfirm "${BOOTSTRAP[@]}"; then
    error "Impossible de synchroniser / mettre à jour le système."
    exit 1
fi

if ! command -v stow &>/dev/null; then
    error "stow est toujours introuvable après installation."
    exit 1
fi

# ------------------------------------------------------------
# Matériel (pilotes graphiques, microcode, son)
# ------------------------------------------------------------
# Avant les autres paquets : Steam ou Wine demandent un pilote Vulkan, et
# pacman en prendrait un au hasard.

HARDWARE_STATUS="ignoré (--sans-materiel)"

if [[ $WITH_HARDWARE -eq 1 ]]; then
    section "MATÉRIEL"
    if "$SCRIPT_DIR/materiel.sh"; then
        HARDWARE_STATUS="configuré"
    else
        HARDWARE_STATUS="échec"
    fi
fi

# ------------------------------------------------------------
# Lecture des listes
# ------------------------------------------------------------

# Les lignes "flatpak:<ID>" sont des applications Flathub, "aur:<nom>"
# des paquets AUR ; tout le reste vient des dépôts pacman. Un nom sans
# "aur:" n'est jamais cherché dans l'AUR : n'importe qui peut y créer
# un paquet portant ce nom.

WANTED_LINES="$(
    awk '!/^[[:space:]]*(#|$)/ { print $1 }' "$PACKAGE_FILE"
    printf '%s\n' "$OPTIONAL_LINES"
)"

# Ollama : variante CUDA ou ROCm selon la carte graphique
if [[ $WITH_HARDWARE -eq 1 ]] && grep -qx ollama <<< "$OPTIONAL_LINES"; then
    WANTED_LINES+=$'\n'"$("$SCRIPT_DIR/materiel.sh" --ollama)"
fi

# Pilotes qui n'existent que dans l'AUR (NVIDIA GTX 750 à 1080 sur Arch)
if [[ $WITH_HARDWARE -eq 1 ]]; then
    WANTED_LINES+=$'\n'"$("$SCRIPT_DIR/materiel.sh" --aur | sed 's/^/aur:/')"
fi

mapfile -t FLATPAK_WANTED < <(sed -n 's/^flatpak:\(.\)/\1/p' <<< "$WANTED_LINES" | sort -u)
mapfile -t AUR_WANTED     < <(sed -n 's/^aur:\(.\)/\1/p' <<< "$WANTED_LINES" | sort -u)
mapfile -t PACKAGES       < <(grep -vE '^(flatpak:|aur:|$)' <<< "$WANTED_LINES" | sort -u)

if [[ ${#PACKAGES[@]} -eq 0 ]]; then
    warning "Aucun paquet trouvé dans $PACKAGE_FILE"
else
    info "${#PACKAGES[@]} paquets demandés"
fi
[[ ${#AUR_WANTED[@]} -gt 0 ]] && info "${#AUR_WANTED[@]} paquets AUR demandés"
[[ ${#FLATPAK_WANTED[@]} -gt 0 ]] && info "${#FLATPAK_WANTED[@]} applications Flatpak demandées"

# ------------------------------------------------------------
# Analyse des paquets
# ------------------------------------------------------------
# Comparaison de listes en une fois (au lieu de 2 appels pacman
# par paquet) : beaucoup plus rapide sur ~400 paquets.

section "ANALYSE DES PAQUETS"

WANTED="$(printf '%s\n' "${PACKAGES[@]}" "${AUR_WANTED[@]}" | sort -u)"
INSTALLED_LIST="$(pacman -Qq | sort -u)"
REPO_LIST="$(pacman -Slq | sort -u)"

mapfile -t INSTALLED    < <(comm -12 <(echo "$WANTED") <(echo "$INSTALLED_LIST") | sed '/^$/d')
mapfile -t MISSING      < <(comm -23 <(echo "$WANTED") <(echo "$INSTALLED_LIST") | sed '/^$/d')
mapfile -t TO_INSTALL   < <(comm -12 <(printf '%s\n' "${MISSING[@]}") <(echo "$REPO_LIST") | sed '/^$/d')
mapfile -t NOT_IN_REPOS < <(comm -23 <(printf '%s\n' "${MISSING[@]}") <(echo "$REPO_LIST") | sed '/^$/d')

# Hors dépôts : à prendre dans l'AUR si la liste le dit, sinon introuvable
mapfile -t NOT_FOUND    < <(comm -23 <(printf '%s\n' "${NOT_IN_REPOS[@]}") <(printf '%s\n' "${AUR_WANTED[@]}") | sed '/^$/d')
mapfile -t NOT_IN_REPOS < <(comm -12 <(printf '%s\n' "${NOT_IN_REPOS[@]}") <(printf '%s\n' "${AUR_WANTED[@]}") | sed '/^$/d')

AUR_TO_INSTALL=()
INSTALLED_NOW=()
FAILED_INSTALL=()
AUR_INSTALLED_NOW=()
AUR_FAILED=()
FLATPAK_PRESENT=()
FLATPAK_TO_INSTALL=()
FLATPAK_INSTALLED_NOW=()
FLATPAK_FAILED=()

echo -e "  ${GREEN}Déjà installés     : ${#INSTALLED[@]}${RESET}"
echo -e "  ${CYAN}À installer (dépôts): ${#TO_INSTALL[@]}${RESET}"
echo -e "  ${YELLOW}À installer (AUR)  : ${#NOT_IN_REPOS[@]}${RESET}"
[[ ${#NOT_FOUND[@]} -gt 0 ]] && echo -e "  ${RED}Absents des dépôts : ${#NOT_FOUND[@]}${RESET}"

# ------------------------------------------------------------
# Installation groupée (dépôts officiels)
# ------------------------------------------------------------

if [[ ${#TO_INSTALL[@]} -gt 0 ]]; then

    section "INSTALLATION (DÉPÔTS OFFICIELS)"
    info "Installation de ${#TO_INSTALL[@]} paquets en une seule transaction..."

    if sudo pacman -S --needed --noconfirm "${TO_INSTALL[@]}"; then

        success "Installation terminée."
        INSTALLED_NOW=("${TO_INSTALL[@]}")

    else

        error "La commande pacman a rencontré une erreur."
        warning "Tentative d'installation individuelle pour identifier les erreurs..."
        echo

        for package in "${TO_INSTALL[@]}"; do

            printf "  %-40s " "$package"

            if output="$(sudo pacman -S --needed --noconfirm "$package" 2>&1)"; then
                echo -e "${GREEN}OK${RESET}"
                INSTALLED_NOW+=("$package")
            else
                echo -e "${RED}ÉCHEC${RESET}"
                tail -n 3 <<< "$output" | sed 's/^/      /'
                FAILED_INSTALL+=("$package")
            fi

        done

    fi

else
    echo
    info "Aucun nouveau paquet à installer depuis les dépôts officiels."
fi

# ------------------------------------------------------------
# AUR
# ------------------------------------------------------------

# N'importe qui peut publier dans l'AUR : les PKGBUILD sont affichés et
# confirmés, et sudo redemande le mot de passe à chaque installation.

if [[ ${#NOT_IN_REPOS[@]} -gt 0 && ! -t 0 ]]; then

    section "AUR"
    warning "Pas de terminal pour relire les PKGBUILD : paquets AUR ignorés."
    AUR_FAILED=("${NOT_IN_REPOS[@]}")

elif [[ ${#NOT_IN_REPOS[@]} -gt 0 ]]; then

    section "AUR"

    AUR_HELPER=""
    for helper in yay paru; do
        if command -v "$helper" &>/dev/null; then
            AUR_HELPER="$helper"
            break
        fi
    done

    # Aucun helper : on installe yay-bin depuis l'AUR
    if [[ -z "$AUR_HELPER" ]]; then

        warning "Aucun helper AUR (yay/paru) détecté : installation de yay-bin..."

        if sudo pacman -S --needed --noconfirm git base-devel; then

            BUILD_DIR="$(mktemp -d)"

            if git clone --depth 1 https://aur.archlinux.org/yay-bin.git "$BUILD_DIR/yay-bin" \
               && cat "$BUILD_DIR/yay-bin/PKGBUILD" \
               && confirm "Construire et installer yay-bin avec ce PKGBUILD ?" \
               && sudo_drop \
               && (cd "$BUILD_DIR/yay-bin" && makepkg -si --noconfirm); then
                success "yay installé."
                AUR_HELPER="yay"
            else
                error "Échec de l'installation de yay."
            fi

            rm -rf -- "$BUILD_DIR"
            BUILD_DIR=""

        else
            error "Impossible d'installer git / base-devel."
        fi
    fi

    if [[ -z "$AUR_HELPER" ]]; then

        warning "Pas de helper AUR : ces paquets sont ignorés."
        AUR_FAILED=("${NOT_IN_REPOS[@]}")

    else

        info "Helper AUR : $AUR_HELPER"
        echo

        # Retire ce qui vient d'être installé (ex : yay-bin bootstrap)
        mapfile -t NOT_IN_REPOS < <(comm -23 <(printf '%s\n' "${NOT_IN_REPOS[@]}") <(pacman -Qq | sort -u) | sed '/^$/d')

        # yay et paru font la même chose : un seul suffit, et compiler l'autre
        # est long (yay entrerait aussi en conflit avec yay-bin)
        mapfile -t NOT_IN_REPOS < <(printf '%s\n' "${NOT_IN_REPOS[@]}" | grep -vxE 'yay|paru' | sed '/^$/d')

        # Une seule requête AUR pour tous les paquets (au lieu d'une
        # par paquet). LC_ALL=C : sortie en anglais ("Name"), quelle
        # que soit la langue du système.
        if [[ ${#NOT_IN_REPOS[@]} -gt 0 ]]; then
            AUR_FOUND="$(LC_ALL=C "$AUR_HELPER" -Si --aur "${NOT_IN_REPOS[@]}" 2>/dev/null \
                | awk -F': ' '/^Name[[:space:]]*:/ { gsub(/[[:space:]]/, "", $2); print $2 }' \
                | sort -u)"

            if [[ -z "$AUR_FOUND" ]] \
               && ! curl -sfI --max-time 10 -o /dev/null https://aur.archlinux.org/; then
                error "AUR injoignable : ces paquets sont ignorés."
                AUR_FAILED=("${NOT_IN_REPOS[@]}")
                NOT_IN_REPOS=()
            fi

            mapfile -t AUR_TO_INSTALL < <(comm -12 <(printf '%s\n' "${NOT_IN_REPOS[@]}") <(echo "$AUR_FOUND") | sed '/^$/d')
            mapfile -t AUR_MISSING    < <(comm -23 <(printf '%s\n' "${NOT_IN_REPOS[@]}") <(echo "$AUR_FOUND") | sed '/^$/d')

            for package in "${AUR_TO_INSTALL[@]}"; do
                echo -e "  ${CYAN}AUR À INSTALLER${RESET} $package"
            done
            for package in "${AUR_MISSING[@]}"; do
                echo -e "  ${RED}INTROUVABLE${RESET}     $package"
                NOT_FOUND+=("$package")
            done
        fi

        if [[ ${#AUR_TO_INSTALL[@]} -gt 0 ]]; then

            echo
            info "Installation de ${#AUR_TO_INSTALL[@]} paquets AUR..."

            # --batchinstall : tout construire puis installer, pour peu de
            # demandes de mot de passe. sudo -k : n'en retient aucun.
            AUR_OPTS=(-S --needed --batchinstall --sudoflags -k)
            case "$AUR_HELPER" in
                yay)  AUR_OPTS+=(--diffmenu --answerdiff All) ;;
                paru) AUR_OPTS+=(--review --nosudoloop) ;;
            esac

            sudo_drop

            if "$AUR_HELPER" "${AUR_OPTS[@]}" "${AUR_TO_INSTALL[@]}"; then

                success "Installation AUR terminée."
                AUR_INSTALLED_NOW=("${AUR_TO_INSTALL[@]}")

            else

                error "Le helper AUR s'est arrêté (erreur ou refus)."
                RETRY=0
                confirm "Réessayer les paquets manquants un par un ?" && RETRY=1

                for package in "${AUR_TO_INSTALL[@]}"; do

                    if pacman -Q "$package" &>/dev/null \
                       || { [[ $RETRY -eq 1 ]] && "$AUR_HELPER" "${AUR_OPTS[@]}" "$package"; }; then
                        success "$package"
                        AUR_INSTALLED_NOW+=("$package")
                    else
                        error "Échec : $package"
                        AUR_FAILED+=("$package")
                    fi

                done

            fi
        fi
    fi

    # Reprise du mot de passe unique pour la suite, si l'AUR l'a coupé
    if [[ -z "$SUDO_KEEPALIVE_PID" ]]; then
        info "Fin de l'AUR : authentification sudo pour la suite..."
        sudo_keep || warning "sudo a échoué : il redemandera le mot de passe à chaque étape."
    fi
fi

# ------------------------------------------------------------
# Flatpak (Flathub)
# ------------------------------------------------------------
# Installation pour tout le système. sudo évite les demandes de mot
# de passe de polkit, une par application.

if [[ ${#FLATPAK_WANTED[@]} -gt 0 ]]; then

    section "FLATPAK"

    if ! command -v flatpak &>/dev/null; then
        warning "flatpak n'est pas installé : il sera installé maintenant."
        sudo pacman -S --needed --noconfirm flatpak
    fi

    if ! command -v flatpak &>/dev/null; then

        error "flatpak est introuvable : applications ignorées."
        FLATPAK_FAILED=("${FLATPAK_WANTED[@]}")

    else

        # Installées pour le système ou pour l'utilisateur
        FLATPAK_LIST="$(flatpak list --app --columns=application | sort -u)"
        mapfile -t FLATPAK_PRESENT    < <(comm -12 <(printf '%s\n' "${FLATPAK_WANTED[@]}") <(echo "$FLATPAK_LIST") | sed '/^$/d')
        mapfile -t FLATPAK_TO_INSTALL < <(comm -23 <(printf '%s\n' "${FLATPAK_WANTED[@]}") <(echo "$FLATPAK_LIST") | sed '/^$/d')

        if [[ ${#FLATPAK_TO_INSTALL[@]} -eq 0 ]]; then

            success "Toutes les applications Flatpak sont déjà installées."

        elif ! sudo flatpak remote-add --system --if-not-exists flathub \
                https://dl.flathub.org/repo/flathub.flatpakrepo; then

            error "Impossible d'ajouter le dépôt Flathub."
            FLATPAK_FAILED=("${FLATPAK_TO_INSTALL[@]}")

        else

            info "Installation de ${#FLATPAK_TO_INSTALL[@]} applications Flatpak..."

            # Une par une : un ID retiré de Flathub ne bloque pas les autres
            for app in "${FLATPAK_TO_INSTALL[@]}"; do
                if sudo flatpak install --system --noninteractive -y flathub "$app"; then
                    success "$app"
                    FLATPAK_INSTALLED_NOW+=("$app")
                else
                    error "Échec : $app"
                    FLATPAK_FAILED+=("$app")
                fi
            done

        fi
    fi
fi

# ------------------------------------------------------------
# GNU Stow
# ------------------------------------------------------------
# Problème fréquent avec hypr : au premier lancement, Hyprland
# génère lui-même ~/.config/hypr/hyprland.lua (ou .conf). Ce vrai
# fichier bloque stow ("existing target is not owned by stow").
# Solution : tout fichier réel qui gêne est déplacé dans
# ~/.dotfiles-backup/<date>/ avant de lier, pour tous les dossiers.

section "GNU STOW"

cd "$SCRIPT_DIR" || {
    error "Impossible d'accéder à $SCRIPT_DIR"
    exit 1
}

STOW_SUCCESS=()
STOW_FAILED=()
BACKED_UP=()

# Dossiers liés dans ~. Liste fixe : un dossier quelconque ajouté au dépôt
# (docs, tests...) ne doit pas atterrir dans ~. sddm et plymouth sont des
# thèmes système, installés plus bas par leur install.sh.
STOW_PACKAGES=(fastfetch fish fonts hypr kitty quickshell wallpaper)

backup_file() {
    local target="$1"
    local dest="$BACKUP_DIR/${target#"$HOME"/}"
    if ! mkdir -p "$(dirname "$dest")" || ! mv -- "$target" "$dest"; then
        error "Sauvegarde impossible : ${target/#$HOME/\~}"
        return 1
    fi
    BACKED_UP+=("${target/#$HOME/\~}")
    PACKAGE_BACKUPS+=("$target")
    warning "Sauvegardé : ${target/#$HOME/\~} -> ${dest/#$HOME/\~}"
}

# Stow a refusé le paquet (il ne change alors rien) : remet ses fichiers
restore_backups() {
    local target
    for target in "${PACKAGE_BACKUPS[@]}"; do
        if [[ ! -e "$target" && ! -L "$target" ]] \
           && mv -- "$BACKUP_DIR/${target#"$HOME"/}" "$target"; then
            warning "Remis en place : ${target/#$HOME/\~}"
        fi
    done
}

# Écarte les liens vers un dépôt déplacé ou une autre copie : stow ne
# reconnaît que ceux de ce dépôt-ci. Vérifie chaque dossier du chemin, stow
# ayant pu lier un dossier entier.
drop_old_links() {
    local package="$1" rel="$2" part="" name
    local -a names
    IFS=/ read -r -a names <<< "$rel"
    for name in "${names[@]}"; do
        part="${part:+$part/}$name"
        if [[ -L "$STOW_TARGET/$part" \
              && "$(readlink -- "$STOW_TARGET/$part")" == *"/$package/$part" \
              && "$(realpath -m -- "$STOW_TARGET/$part")" != "$SCRIPT_DIR/"* ]]; then
            backup_file "$STOW_TARGET/$part"
            return
        fi
    done
}

# Dossier réel, sinon stow lierait ~/.local/share/fonts entier vers le
# dépôt et toute police installée plus tard y atterrirait.
mkdir -p "$HOME/.local/share/fonts"
# Idem : LumiShell y génère les couleurs, fish ses variables, et chaque PC
# peut y avoir un local.conf / local.fish.
mkdir -p "$HOME/.config/kitty" "$HOME/.config/fish"
# Idem : local.lua, les réglages propres à ce PC.
mkdir -p "$HOME/.config/hypr"
# Idem : une image enregistrée dans ~/Pictures n'a rien à faire dans le dépôt.
mkdir -p "$HOME/Pictures"

for package in "${STOW_PACKAGES[@]}"; do

    if [[ ! -d "$package" ]]; then
        error "Dossier absent du dépôt : $package"
        STOW_FAILED+=("$package")
        continue
    fi

    info "Stow : $package"
    PACKAGE_BACKUPS=()

    # Fichiers réels et liens étrangers qui bloqueraient stow
    while IFS= read -r -d '' file; do
        rel="${file#"$package"/}"
        target="$STOW_TARGET/$rel"
        drop_old_links "$package" "$rel"
        # Ignorer ce qui pointe déjà dans le dépôt (dossier entier
        # lié par stow, ex : ~/.config/quickshell -> LumiC/...)
        if [[ ( -L "$target" || ( -e "$target" && ! -d "$target" ) ) \
              && "$(realpath -m -- "$target")" != "$SCRIPT_DIR/"* ]]; then
            backup_file "$target"
        fi
    done < <(find "$package" \( -type f -o -type l \) -print0)

    # Config Hyprland générée en .conf alors que le dépôt fournit
    # hyprland.lua : on l'écarte pour qu'elle ne soit pas chargée.
    if [[ "$package" == "hypr" && -f "$package/.config/hypr/hyprland.lua" \
          && -f "$STOW_TARGET/.config/hypr/hyprland.conf" \
          && ! -L "$STOW_TARGET/.config/hypr/hyprland.conf" ]]; then
        backup_file "$STOW_TARGET/.config/hypr/hyprland.conf"
    fi

    # --restow : relance sans erreur et prend en compte les
    # fichiers ajoutés / supprimés depuis la dernière fois.
    if stow --restow \
        --dir="$SCRIPT_DIR" \
        --target="$STOW_TARGET" \
        "$package"; then

        success "$package"
        STOW_SUCCESS+=("$package")

    else

        error "Échec : $package"
        STOW_FAILED+=("$package")
        restore_backups

    fi

    echo
done

# ------------------------------------------------------------
# fish par défaut (kitty ouvre le shell de connexion)
# ------------------------------------------------------------

section "SHELL"

SHELL_STATUS="fish"
FISH_BIN="$(command -v fish || true)"

if [[ -z "$FISH_BIN" ]]; then
    warning "fish n'est pas installé : shell par défaut inchangé."
    SHELL_STATUS="inchangé (fish absent)"
elif [[ "$(getent passwd "$(id -un)" | cut -d: -f7)" == */fish ]]; then
    success "fish est déjà le shell par défaut."
elif sudo chsh -s "$FISH_BIN" "$(id -un)"; then
    success "fish est le shell par défaut (à la prochaine connexion)."
else
    error "Impossible de définir fish comme shell par défaut."
    SHELL_STATUS="échec"
fi

# ------------------------------------------------------------
# SDDM (lancé par défaut au démarrage)
# ------------------------------------------------------------

command -v fc-cache &>/dev/null && fc-cache -f "$HOME/.local/share/fonts"

section "SDDM"

SDDM_STATUS="non installé"

if pacman -Q sddm &>/dev/null; then

    if systemctl is-enabled sddm.service &>/dev/null; then
        success "sddm est déjà lancé par défaut au démarrage."
        SDDM_STATUS="déjà activé"
    # --force : remplace un autre gestionnaire de connexion
    # (gdm, lightdm...) déjà défini comme display-manager.
    elif sudo systemctl enable --force sddm.service; then
        success "sddm activé : il se lancera au prochain démarrage."
        SDDM_STATUS="activé"
    else
        error "Impossible d'activer sddm."
        SDDM_STATUS="échec"
    fi

    if "$SCRIPT_DIR/sddm/install.sh"; then
        success "Thème SDDM LumiShell installé."
    else
        error "Échec de l'installation du thème SDDM."
        SDDM_STATUS="échec"
    fi

else
    warning "sddm n'est pas installé : activation ignorée."
fi

# ------------------------------------------------------------
# Écran de démarrage (Plymouth)
# ------------------------------------------------------------

section "ÉCRAN DE DÉMARRAGE"

PLYMOUTH_STATUS="non installé"

if command -v plymouth-set-default-theme &>/dev/null; then
    if "$SCRIPT_DIR/plymouth/install.sh"; then
        PLYMOUTH_STATUS="lumikill"
    else
        error "Échec de l'installation de l'écran de démarrage."
        PLYMOUTH_STATUS="échec"
    fi
else
    warning "plymouth n'est pas installé : étape ignorée."
fi

# ------------------------------------------------------------
# Services système utilisés par LumiShell
# ------------------------------------------------------------
# bluetooth : module Bluetooth de la barre (BlueZ via D-Bus)
# power-profiles-daemon : profils énergie (Super+P)
# NetworkManager : module Wi-Fi (nmcli)

section "SERVICES"

SERVICES_FAILED=()

for svc in bluetooth power-profiles-daemon NetworkManager; do
    if ! systemctl list-unit-files "$svc.service" &>/dev/null \
       || ! systemctl list-unit-files "$svc.service" | grep -q "^$svc.service"; then
        warning "$svc n'est pas installé : ignoré."
    elif systemctl is-enabled "$svc.service" &>/dev/null \
         && systemctl is-active "$svc.service" &>/dev/null; then
        success "$svc déjà activé."
    elif sudo systemctl enable --now "$svc.service"; then
        success "$svc activé et démarré."
    else
        error "Impossible d'activer $svc."
        SERVICES_FAILED+=("$svc")
    fi
done

# GameMode : sa règle polkit n'autorise que les membres du groupe gamemode à
# passer le processeur en mode performance ; sans lui, l'appel est refusé.
if getent group gamemode &>/dev/null && ! id -nG "$(id -un)" | grep -qw gamemode; then
    if sudo usermod -aG gamemode "$(id -un)"; then
        success "Groupe gamemode ajouté (actif à la prochaine connexion)."
    else
        warning "Impossible de t'ajouter au groupe gamemode : GameMode ne réglera pas le processeur."
    fi
fi

# ------------------------------------------------------------
# Contrôle du matériel
# ------------------------------------------------------------

if [[ $WITH_HARDWARE -eq 1 ]]; then
    section "CONTRÔLE DU MATÉRIEL"
    "$SCRIPT_DIR/materiel.sh" --verif \
        || warning "À revoir après un redémarrage : ./materiel.sh --verif"
fi

# ------------------------------------------------------------
# Résumé
# ------------------------------------------------------------

section "RÉSUMÉ"

echo -e "${GREEN}Déjà installés : $(( ${#INSTALLED[@]} + ${#FLATPAK_PRESENT[@]} ))${RESET}"

if [[ ${#INSTALLED_NOW[@]} -gt 0 ]]; then
    echo -e "${GREEN}Installés maintenant (dépôts) : ${#INSTALLED_NOW[@]}${RESET}"
fi

if [[ ${#AUR_INSTALLED_NOW[@]} -gt 0 ]]; then
    echo -e "${GREEN}Installés maintenant (AUR) : ${#AUR_INSTALLED_NOW[@]}${RESET}"
fi

if [[ ${#FLATPAK_INSTALLED_NOW[@]} -gt 0 ]]; then
    echo -e "${GREEN}Installés maintenant (Flatpak) : ${#FLATPAK_INSTALLED_NOW[@]}${RESET}"
fi

print_list() {
    local title="$1"; shift
    [[ $# -eq 0 ]] && return
    echo
    echo -e "${RED}${title} : $#${RESET}"
    printf '  - %s\n' "$@"
}

print_list "Paquets introuvables" "${NOT_FOUND[@]}"
print_list "Paquets (dépôts) dont l'installation a échoué" "${FAILED_INSTALL[@]}"
print_list "Paquets AUR dont l'installation a échoué" "${AUR_FAILED[@]}"
print_list "Applications Flatpak dont l'installation a échoué" "${FLATPAK_FAILED[@]}"

echo
echo -e "${GREEN}Dotfiles Stow réussis : ${#STOW_SUCCESS[@]}${RESET}"

print_list "Stow en échec" "${STOW_FAILED[@]}"

if [[ ${#BACKED_UP[@]} -gt 0 ]]; then
    echo
    echo -e "${YELLOW}Fichiers existants sauvegardés : ${#BACKED_UP[@]} (dans ${BACKUP_DIR/#$HOME/\~})${RESET}"
fi

echo
echo -e "Paquets optionnels : ${GROUPS_CHOSEN[*]:-aucun}"
echo -e "Matériel : $HARDWARE_STATUS"
echo -e "SDDM : $SDDM_STATUS"
echo -e "Shell par défaut : $SHELL_STATUS"
echo -e "Écran de démarrage : $PLYMOUTH_STATUS"

print_list "Services en échec" "${SERVICES_FAILED[@]}"

echo
echo "============================================================"

STATUS=0
if [[ ${#NOT_FOUND[@]} -gt 0 ||
      ${#FAILED_INSTALL[@]} -gt 0 ||
      ${#AUR_FAILED[@]} -gt 0 ||
      ${#FLATPAK_FAILED[@]} -gt 0 ||
      ${#STOW_FAILED[@]} -gt 0 ||
      ${#SERVICES_FAILED[@]} -gt 0 ||
      "$HARDWARE_STATUS" == "échec" ||
      "$SHELL_STATUS" == "échec" ||
      "$PLYMOUTH_STATUS" == "échec" ||
      "$SDDM_STATUS" == "échec" ]]; then

    warning "Terminé avec certaines erreurs."
    STATUS=1

else

    success "Tout est terminé avec succès."

fi

# Noyau remplacé : ses modules ne sont plus sur le disque
if [[ ! -d "/usr/lib/modules/$(uname -r)" ]]; then
    warning "Le noyau a été mis à jour : redémarre avant d'utiliser le système."
fi

echo
exit "$STATUS"
