#!/bin/bash

# ============================================================
# Bazzite (Fedora atomique) - paquets + GNU Stow + SDDM
# ============================================================
# Lancé par download.sh. /usr est en lecture seule : les paquets rpm
# n'existent qu'après un redémarrage. Le script se lance donc deux fois :
#   1. il ajoute les paquets, lie les dotfiles, puis demande de redémarrer ;
#   2. relancé, il installe et active l'écran de connexion (SDDM).
# Il voit seul où il en est et peut être relancé sans risque.
#
#   ./download.sh              installe
#   ./download.sh --plymouth   installe aussi l'écran de démarrage

set -uo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
PACKAGE_FILE="$SCRIPT_DIR/bazzite/paquet-bazzite.txt"
XWAYLAND="xorg-x11-server-Xwayland(x86-64)"
COPR="lionheartp/Hyprland"
COPR_REPO="/etc/yum.repos.d/lionheartp-hyprland.repo"
BREW="${LUMIC_BREW:-/home/linuxbrew/.linuxbrew/bin/brew}"   # remplaçable pour les tests

REPORT="${XDG_CACHE_HOME:-$HOME/.cache}/lumic-bazzite-erreur.txt"

source "$SCRIPT_DIR/lib/commun.sh" || exit 1

# Outils Homebrew (stow) utilisables ici aussi, après ceux du système
export PATH="$PATH:${BREW%/*}"

WITH_PLYMOUTH=0
for arg in "$@"; do
    case "$arg" in
        --plymouth) WITH_PLYMOUTH=1 ;;
        *) echo "Usage : ./download.sh [--plymouth]" >&2; exit 2 ;;
    esac
done

# ------------------------------------------------------------
# Vérifications
# ------------------------------------------------------------

if [[ $EUID -eq 0 ]]; then
    error "Ne lance pas ce script en root (brew et stow doivent tourner en utilisateur)."
    exit 1
fi

for command in rpm-ostree rpm jq awk sudo comm curl; do
    if ! command -v "$command" &>/dev/null; then
        error "Commande manquante : $command"
        exit 1
    fi
done

if [[ ! -f "$PACKAGE_FILE" ]]; then
    error "Fichier introuvable : $PACKAGE_FILE"
    exit 1
fi

wanted() { awk -v p="$1:" 'index($1, p) == 1 { print substr($1, length(p) + 1) }' "$PACKAGE_FILE" | sed '/^$/d' | sort -u; }
mapfile -t RPM_WANTED     < <(wanted rpm)
mapfile -t BREW_WANTED    < <(wanted brew)
mapfile -t CASK_WANTED    < <(wanted cask)
mapfile -t FLATPAK_WANTED < <(wanted flatpak)

info "Authentification sudo..."
sudo_keep || { error "sudo a échoué."; exit 1; }

PRESENT=0
RPM_LAYERED=()
RPM_FAILED=()
BREW_DONE=()
BREW_FAILED=()
FLATPAK_DONE=()
FLATPAK_FAILED=()

# ------------------------------------------------------------
# Paquets système (rpm-ostree)
# ------------------------------------------------------------

section "PAQUETS SYSTÈME"

# rpm-ostree ne fait qu'une opération à la fois, et Bazzite se met à jour tout
# seul en arrière-plan : on attend la fin (30 min au plus).
wait_ostree() {
    local i
    for ((i = 0; i < 360; i++)); do
        [[ "$(rpm-ostree status --json 2>/dev/null | jq -r '.transaction // empty | tostring')" ]] || return 0
        ((i)) || info "Bazzite se met déjà à jour : attente de la fin (Ctrl+C pour abandonner)..."
        sleep 5
    done
    error "La mise à jour de Bazzite dure encore : relance ./download.sh plus tard."
    return 1
}

# layer <commande rpm-ostree...> : affiche et garde la sortie dans $LAYER_LOG ;
# recommence si une mise à jour a démarré entre-temps
LAYER_LOG=""
layer() {
    local try
    for try in 1 2 3; do
        wait_ostree || return 1
        LAYER_LOG="$(LC_ALL=C sudo rpm-ostree "$@" 2>&1 | tee -a /dev/stderr; exit "${PIPESTATUS[0]}")" && return 0
        grep -q "Transaction in progress" <<< "$LAYER_LOG" || return 1
        sleep 5
    done
    return 1
}

wait_ostree || exit 1

if ! STATUS_JSON="$(rpm-ostree status --json)"; then
    error "rpm-ostree ne répond pas : rien n'a été installé."
    exit 1
fi

# Déploiement en attente : ce qui y est déjà demandé n'est pas à refaire
PENDING="$(jq -r '.deployments[0] | select(.booted | not) | "oui"' <<< "$STATUS_JSON")"
PENDING_PKGS=""
if [[ -n "$PENDING" ]]; then
    PENDING_PKGS="$(jq -r '.deployments[0]
        | (."requested-packages" // []) + (."requested-local-packages" // []) | .[]' <<< "$STATUS_JSON")"
    info "Une version du système attend déjà un redémarrage : elle est prise en compte."
fi

RPM_MISSING=()
RPM_TO_LAYER=()
for package in "${RPM_WANTED[@]}"; do
    if rpm -q "$package" &>/dev/null; then
        PRESENT=$((PRESENT + 1))
        continue
    fi
    RPM_MISSING+=("$package")
    grep -qxF -- "$package" <<< "$PENDING_PKGS" || RPM_TO_LAYER+=("$package")
done

echo -e "  ${GREEN}Déjà installés            : $PRESENT${RESET}"
echo -e "  ${YELLOW}En attente de redémarrage : $(( ${#RPM_MISSING[@]} - ${#RPM_TO_LAYER[@]} ))${RESET}"
echo -e "  ${CYAN}À ajouter                 : ${#RPM_TO_LAYER[@]}${RESET}"

# Bazzite a déjà ce que ces deux paquets demandent, mais sous un autre nom :
# un paquet vide fait le lien (voir les .spec). links_for <paquets...> remplit LOCAL.
LOCAL=()
links_for() {
    LOCAL=()
    [[ " $* " != *" hyprland "* ]] || add_link lumic-xwayland "$XWAYLAND"
    [[ " $* " != *" sddm "* ]] || add_link lumic-fonds desktop-backgrounds-compat
}
add_link() {
    rpm -q --whatprovides "$2" &>/dev/null || grep -q "$1" <<< "$PENDING_PKGS" \
        || LOCAL+=("$SCRIPT_DIR/bazzite/$1.rpm")
}

# Échec groupé : un seul paquet peut bloquer tous les autres. Une simulation
# écarte ceux dont les dépendances manquent ; si cela ne suffit pas (fichiers en
# conflit, invisibles en simulation), chacun est ajouté pour de vrai, un par un.
layer_partial() {
    local package
    local -a ok=()
    info "Recherche des paquets qui bloquent (simulation, un par un)..."
    for package in "${RPM_TO_LAYER[@]}"; do
        wait_ostree || break
        links_for "$package"
        if sudo rpm-ostree install --dry-run --idempotent "${LOCAL[@]}" "$package" &>/dev/null; then
            ok+=("$package")
        else
            error "Bloqué : $package"
            RPM_FAILED+=("$package")
        fi
    done
    if [[ ${#ok[@]} -gt 0 && ${#RPM_FAILED[@]} -gt 0 ]]; then
        links_for "${ok[@]}"
        if layer install --idempotent "${LOCAL[@]}" "${ok[@]}"; then
            RPM_LAYERED=("${ok[@]}")
            return
        fi
    fi
    [[ ${#ok[@]} -gt 0 ]] || return
    info "Ajout réel un par un (long : une à deux minutes par paquet)..."
    for package in "${ok[@]}"; do
        links_for "$package"
        if layer install --idempotent "${LOCAL[@]}" "$package"; then
            RPM_LAYERED+=("$package")
        else
            error "Bloqué : $package"
            RPM_FAILED+=("$package")
        fi
    done
}

# De quoi comprendre l'échec sans tout recopier à la main
write_report() {
    mkdir -p "${REPORT%/*}"
    {
        echo "== erreur"; echo "$1"
        echo; echo "== paquets en échec"; printf '%s\n' "${RPM_FAILED[@]}"
        echo; echo "== rpm-ostree status"; rpm-ostree status
        echo; echo "== versions déjà installées (et leur origine)"
        rpm -qa --qf '%{NAME} %{VERSION}-%{RELEASE} | %{VENDOR}\n' | grep -iE '^(hypr|aquamarine|quickshell|awww|kitty|sddm|terra-xorg)' | sort
        echo; echo "== dépôts"; ls /etc/yum.repos.d
    } > "$REPORT" 2>&1
}

# Hyprland et Quickshell ne sont pas dans Fedora : dépôt COPR
add_copr() {
    local fedora url tmp
    [[ -s "$COPR_REPO" ]] && return 0
    fedora="$(rpm -E %fedora)"
    url="https://download.copr.fedorainfracloud.org/results/$COPR/fedora-$fedora-x86_64/repodata/repomd.xml"
    if ! curl -sfI --max-time 20 -o /dev/null "$url"; then
        error "Le dépôt COPR $COPR est injoignable, ou n'existe pas encore pour Fedora $fedora."
        return 1
    fi
    tmp="$(mktemp)"
    if curl -sfL --max-time 20 -o "$tmp" \
            "https://copr.fedorainfracloud.org/coprs/$COPR/repo/fedora-$fedora/repo.repo" \
       && grep -q '^gpgcheck=1' "$tmp" \
       && sudo install -m 644 "$tmp" "$COPR_REPO"; then
        rm -f "$tmp"
        success "Dépôt COPR ajouté : $COPR (tenu par un particulier, paquets signés)."
        return 0
    fi
    rm -f "$tmp"
    error "Impossible d'ajouter le dépôt COPR $COPR."
    return 1
}

if [[ ${#RPM_TO_LAYER[@]} -gt 0 ]]; then
    if ! add_copr; then
        RPM_FAILED=("${RPM_TO_LAYER[@]}")
    else
        links_for "${RPM_TO_LAYER[@]}"
        if rpm -q hyprland &>/dev/null; then
            info "Hyprland $(rpm -q --qf '%{VERSION} (%{VENDOR})' hyprland) est déjà là : il est gardé."
        fi
        info "Ajout de ${#RPM_TO_LAYER[@]} paquets au système (plusieurs minutes)..."
        if layer install --idempotent "${LOCAL[@]}" "${RPM_TO_LAYER[@]}"; then
            RPM_LAYERED=("${RPM_TO_LAYER[@]}")
        else
            error "rpm-ostree a échoué : le système n'a pas été modifié (détail ci-dessus)."
            if [[ "${LOCAL[*]}" == *lumic-xwayland* && -t 0 ]] && grep -qiE "xwayland" <<< "$LAYER_LOG" && rpm -q terra-xorg-x11-server-Xwayland &>/dev/null; then
                echo
                echo "L'erreur vient de Xwayland. Une autre méthode existe :"
                echo "remplacer le Xwayland de Bazzite (réglé pour les jeux) par celui de Fedora."
                echo "Pour revenir en arrière : rpm-ostree override reset terra-xorg-x11-server-Xwayland"
                if confirm "Essayer ce remplacement ?"; then
                    links_for sddm
                    ARGS=(--install xorg-x11-server-Xwayland)
                    for package in "${RPM_TO_LAYER[@]}"; do ARGS+=(--install "$package"); done
                    for package in "${LOCAL[@]}"; do ARGS+=(--install "$package"); done
                    if layer override remove terra-xorg-x11-server-Xwayland "${ARGS[@]}"; then
                        RPM_LAYERED=("${RPM_TO_LAYER[@]}")
                    else
                        error "Le remplacement a échoué aussi : le système n'a pas été modifié."
                    fi
                fi
            fi
            if [[ ${#RPM_LAYERED[@]} -eq 0 ]]; then
                first_error="$LAYER_LOG"
                layer_partial
                write_report "$first_error"
            fi
        fi
        [[ ${#RPM_LAYERED[@]} -gt 0 ]] && success "Paquets ajoutés : actifs après redémarrage."
    fi
fi

# ------------------------------------------------------------
# Homebrew (outils en ligne de commande, polices)
# ------------------------------------------------------------

section "HOMEBREW"

# brew_install <option> <noms...> : --formula ou --cask
brew_install() {
    local kind="$1" name
    local -a todo
    shift
    mapfile -t todo < <(comm -23 <(printf '%s\n' "$@" | sort -u) <("$BREW" list "$kind" -1 2>/dev/null | sort -u) | sed '/^$/d')
    PRESENT=$((PRESENT + $# - ${#todo[@]}))
    [[ ${#todo[@]} -eq 0 ]] && return
    if "$BREW" install "$kind" "${todo[@]}"; then
        BREW_DONE+=("${todo[@]}")
        return
    fi
    warning "Échec groupé : essai un par un pour trouver le fautif..."
    for name in "${todo[@]}"; do
        if "$BREW" install "$kind" "$name"; then
            BREW_DONE+=("$name")
        else
            error "Échec : $name"
            BREW_FAILED+=("$name")
        fi
    done
}

if [[ -x "$BREW" ]]; then
    [[ ${#BREW_WANTED[@]} -gt 0 ]] && brew_install --formula "${BREW_WANTED[@]}"
    [[ ${#CASK_WANTED[@]} -gt 0 ]] && brew_install --cask "${CASK_WANTED[@]}"
    [[ ${#BREW_FAILED[@]} -eq 0 ]] && success "Outils Homebrew en place."
else
    error "Homebrew est introuvable ($BREW) : sur Bazzite, brew-setup.service l'installe au démarrage."
    BREW_FAILED=("${BREW_WANTED[@]}" "${CASK_WANTED[@]}")
fi

# ------------------------------------------------------------
# Flatpak (Flathub)
# ------------------------------------------------------------

section "FLATPAK"

mapfile -t FLATPAK_TODO < <(comm -23 <(printf '%s\n' "${FLATPAK_WANTED[@]}") \
    <(flatpak list --app --columns=application 2>/dev/null | sort -u) | sed '/^$/d')
PRESENT=$((PRESENT + ${#FLATPAK_WANTED[@]} - ${#FLATPAK_TODO[@]}))

if [[ ${#FLATPAK_TODO[@]} -eq 0 ]]; then
    success "Toutes les applications Flatpak sont déjà installées."
elif ! sudo flatpak remote-add --system --if-not-exists flathub \
        https://dl.flathub.org/repo/flathub.flatpakrepo; then
    error "Impossible d'ajouter le dépôt Flathub."
    FLATPAK_FAILED=("${FLATPAK_TODO[@]}")
else
    # Une par une : un ID retiré de Flathub ne bloque pas les autres
    for app in "${FLATPAK_TODO[@]}"; do
        if sudo flatpak install --system --noninteractive -y flathub "$app"; then
            success "$app"
            FLATPAK_DONE+=("$app")
        else
            error "Échec : $app"
            FLATPAK_FAILED+=("$app")
        fi
    done
fi

# ------------------------------------------------------------
# Dotfiles et fish tout de suite ; SDDM une fois les paquets actifs
# ------------------------------------------------------------

STOW_SUCCESS=()
STOW_FAILED=()
BACKED_UP=()
SERVICES_FAILED=()
SHELL_STATUS="après redémarrage"
SDDM_STATUS="après redémarrage"
PLYMOUTH_STATUS="non demandé (./download.sh --plymouth)"
NEED_REBOOT=0
[[ ${#RPM_MISSING[@]} -gt ${#RPM_FAILED[@]} ]] && NEED_REBOOT=1

if command -v stow &>/dev/null; then

    source "$SCRIPT_DIR/lib/liaisons.sh"
    command -v fc-cache &>/dev/null && fc-cache -f "$HOME/.local/share/fonts"

    # Icônes du shell et de l'écran de connexion (voir le fichier)
    sudo install -D -m 644 "$SCRIPT_DIR/bazzite/60-lumic-icones.conf" /etc/fonts/conf.d/60-lumic-icones.conf \
        || warning "Règle de police non installée : certaines icônes seront fausses."

    section "SDDM"

    # Bazzite démarre avec plasmalogin. Il n'est remplacé que si SDDM et son
    # thème sont bien en place ; il reste installé, en secours.
    if ! rpm -q sddm &>/dev/null; then
        warning "sddm n'est pas encore installé : l'écran de connexion de Bazzite reste en place."
        [[ $NEED_REBOOT -eq 1 ]] || SDDM_STATUS="non installé"
    elif ! "$SCRIPT_DIR/sddm/install.sh"; then
        error "Échec du thème SDDM : l'écran de connexion n'est pas changé."
        SDDM_STATUS="échec"
    elif systemctl is-enabled sddm.service &>/dev/null; then
        success "sddm est déjà lancé par défaut au démarrage."
        SDDM_STATUS="déjà activé"
    elif sudo systemctl enable --force sddm.service; then
        success "sddm activé : il se lancera au prochain démarrage (choisis la session Hyprland)."
        SDDM_STATUS="activé (retour : sudo systemctl enable --force plasmalogin.service)"
    else
        error "Impossible d'activer sddm."
        SDDM_STATUS="échec"
    fi

    # tuned-ppd remplace power-profiles-daemon sur Bazzite (même interface)
    section "SERVICES"

    for svc in bluetooth tuned-ppd NetworkManager; do
        if ! systemctl list-unit-files "$svc.service" 2>/dev/null | grep -q "^$svc.service"; then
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

    if [[ $WITH_PLYMOUTH -eq 1 && $NEED_REBOOT -eq 1 ]]; then
        PLYMOUTH_STATUS="après redémarrage (relance avec --plymouth)"
    elif [[ $WITH_PLYMOUTH -eq 1 ]]; then
        section "ÉCRAN DE DÉMARRAGE"
        if "$SCRIPT_DIR/plymouth/install.sh"; then
            PLYMOUTH_STATUS="lumikill"
        else
            error "Échec de l'installation de l'écran de démarrage."
            PLYMOUTH_STATUS="échec"
        fi
    fi

else
    error "stow est introuvable (Homebrew) : dotfiles non liés."
    SHELL_STATUS="impossible (stow absent)"
    SDDM_STATUS="impossible (stow absent)"
    [[ $WITH_PLYMOUTH -eq 1 ]] && PLYMOUTH_STATUS="pas encore"
    STOW_FAILED=("tous (stow absent)")
fi

# ------------------------------------------------------------
# Résumé
# ------------------------------------------------------------

section "RÉSUMÉ"

echo -e "${GREEN}Déjà installés : $PRESENT${RESET}"
[[ ${#RPM_LAYERED[@]} -gt 0 ]]  && echo -e "${GREEN}Ajoutés au système : ${#RPM_LAYERED[@]}${RESET}"
[[ ${#BREW_DONE[@]} -gt 0 ]]    && echo -e "${GREEN}Installés (Homebrew) : ${#BREW_DONE[@]}${RESET}"
[[ ${#FLATPAK_DONE[@]} -gt 0 ]] && echo -e "${GREEN}Installés (Flatpak) : ${#FLATPAK_DONE[@]}${RESET}"

print_list "Paquets système en échec" "${RPM_FAILED[@]}"
print_list "Homebrew en échec" "${BREW_FAILED[@]}"
print_list "Flatpak en échec" "${FLATPAK_FAILED[@]}"
print_list "Stow en échec" "${STOW_FAILED[@]}"
print_list "Services en échec" "${SERVICES_FAILED[@]}"

echo
echo "Dotfiles liés : ${#STOW_SUCCESS[@]}"
[[ ${#BACKED_UP[@]} -gt 0 ]] && echo -e "${YELLOW}Fichiers existants sauvegardés : ${#BACKED_UP[@]} (dans ${BACKUP_DIR/#$HOME/\~})${RESET}"
echo "SDDM : $SDDM_STATUS"
echo "Shell par défaut : $SHELL_STATUS"
echo "Écran de démarrage : $PLYMOUTH_STATUS"
command -v wl-clip-persist &>/dev/null \
    || echo "wl-clip-persist (facultatif) : absent des dépôts, voir bazzite/paquet-bazzite.txt"
echo
echo "============================================================"

STATUS=0
if [[ $(( ${#RPM_FAILED[@]} + ${#BREW_FAILED[@]} + ${#FLATPAK_FAILED[@]} + ${#STOW_FAILED[@]} + ${#SERVICES_FAILED[@]} )) -gt 0 \
      || "$SHELL_STATUS" == "échec" || "$SDDM_STATUS" == "échec" || "$PLYMOUTH_STATUS" == "échec" ]]; then
    warning "Terminé avec certaines erreurs."
    STATUS=1
fi

if [[ ${#RPM_FAILED[@]} -gt 0 ]]; then
    warning "Des paquets système manquent. Détails à transmettre : ${REPORT/#$HOME/\~}"
fi
if [[ $NEED_REBOOT -eq 1 ]]; then
    warning "PAS ENCORE FINI : redémarre, puis relance ./download.sh pour la suite."
elif [[ $STATUS -eq 0 ]]; then
    success "Tout est terminé avec succès."
fi

echo
exit "$STATUS"
