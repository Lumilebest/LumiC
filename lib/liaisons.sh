# Lie les dossiers du dépôt dans ~ avec stow et met fish par défaut.
# À sourcer après lib/commun.sh, avec SCRIPT_DIR défini.
# Chemins réels : sur Bazzite, /home est un lien vers /var/home.

STOW_TARGET="$(realpath -- "$HOME")"
BACKUP_DIR="$STOW_TARGET/.dotfiles-backup/$(date '+%Y%m%d-%H%M%S')"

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
    local dest="$BACKUP_DIR/${target#"$STOW_TARGET"/}"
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
           && mv -- "$BACKUP_DIR/${target#"$STOW_TARGET"/}" "$target"; then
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
# Fedora le trouve d'abord dans /usr/sbin, un chemin absent de /etc/shells
[[ -x /usr/bin/fish ]] && FISH_BIN=/usr/bin/fish

if [[ -z "$FISH_BIN" ]]; then
    warning "fish n'est pas installé : shell par défaut inchangé."
    SHELL_STATUS="inchangé (fish absent)"
elif [[ "$(getent passwd "$(id -un)" | cut -d: -f7)" == */fish ]]; then
    success "fish est déjà le shell par défaut."
elif sudo usermod -s "$FISH_BIN" "$(id -un)"; then   # chsh manque sur Bazzite
    success "fish est le shell par défaut (à la prochaine connexion)."
else
    error "Impossible de définir fish comme shell par défaut."
    SHELL_STATUS="échec"
fi
