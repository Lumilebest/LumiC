# Fonctions communes à download.sh (Arch) et bazzite/install.sh. À sourcer.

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

print_list() {
    local title="$1"; shift
    [[ $# -eq 0 ]] && return
    echo
    echo -e "${RED}${title} : $#${RESET}"
    printf '  - %s\n' "$@"
}
