#!/bin/bash
# Installe l'écran de démarrage « lumikill » et reconstruit l'image de
# démarrage. Ne fait rien si le thème en place est déjà à jour.
#   ./install.sh            installe
#   ./install.sh --remove   remet le thème d'avant
# Bazzite : facultatif, lancé par « download.sh --plymouth ». Voir atomique().
set -euo pipefail

here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
theme=/usr/share/plymouth/themes/lumikill
saved=/var/lib/lumishell/plymouth-previous   # thème à remettre avec --remove

[[ $EUID -ne 0 ]] || { echo "À lancer en utilisateur normal (sudo est demandé au besoin)." >&2; exit 1; }
# Bazzite (Fedora atomique) : /usr est en lecture seule, le thème va donc dans
# /etc/plymouth. L'image de démarrage fournie n'a pas le moteur « script » de
# Plymouth : rpm-ostree doit la refabriquer ici, à chaque mise à jour du
# système (environ une minute de plus). Si elle échoue, rien ne change ; si le
# nouveau démarrage pose problème, l'ancien reste dans le menu de démarrage.
tmp=""
atomique() {
    local dir=/etc/plymouth/themes conf=/etc/plymouth/plymouthd.conf
    local state=/var/lib/lumishell/plymouth-atomique regen
    local -a args
    tmp="${tmp:-$(mktemp -d)}"   # global : lu par trap, et repris si la fonction se rappelle
    trap 'rm -rf "$tmp"' EXIT

    # État du prochain démarrage (le premier de la liste)
    rpm-ostree status --json >"$tmp/status"
    regen="$(jq -r '.deployments[0]["regenerate-initramfs"] // false' "$tmp/status")"
    mapfile -t args < <(jq -r '.deployments[0]["initramfs-args"] // [] | .[] | "--arg=" + .' "$tmp/status")
    # Sans argument, rpm-ostree refuse de refabriquer une image déjà activée
    [[ ${#args[@]} -gt 0 ]] || args=(--arg=--no-hostonly)

    if [[ "${1:-}" == --remove ]]; then
        [[ -d "$state" ]] || { echo "Écran de démarrage lumikill non installé."; return 0; }
        if [[ -e "$state/plymouthd.conf" ]]; then sudo cp "$state/plymouthd.conf" "$conf"; else sudo rm -f "$conf"; fi
        if [[ -e "$state/initramfs-perso" ]]; then sudo rpm-ostree initramfs --enable "${args[@]}"
        elif [[ "$regen" == true ]]; then sudo rpm-ostree initramfs --disable
        fi
        if [[ -e "$state/paquet" ]] && jq -e '.deployments[0]["requested-packages"] | index("plymouth-plugin-script")' "$tmp/status" >/dev/null; then
            sudo rpm-ostree uninstall plymouth-plugin-script
        fi
        sudo rm -rf "$dir/lumikill" "$state"
        echo "Écran de démarrage d'origine remis, au prochain démarrage."
        return 0
    fi

    cp -r "$here/lumikill" "$tmp/"
    sed -i "s|/usr/share/plymouth/themes|$dir|" "$tmp/lumikill/lumikill.plymouth"
    if [[ "$regen" == true && -e "$state/complet" ]] && diff -rq "$tmp/lumikill" "$dir/lumikill" >/dev/null 2>&1; then
        echo "Écran de démarrage déjà à jour."
        return 0
    fi

    # Ce qu'il faudra remettre avec --remove (première installation seulement)
    if [[ ! -d "$state" ]]; then
        sudo install -d -m 755 "$state"
        [[ ! -e "$conf" ]] || sudo cp "$conf" "$state/plymouthd.conf"
        [[ "$regen" != true ]] || sudo touch "$state/initramfs-perso"
    fi
    sudo rm -f "$state/complet"

    if ! jq -e '.deployments[0].packages // [] | index("plymouth-plugin-script")' "$tmp/status" >/dev/null; then
        sudo touch "$state/paquet"
        sudo rpm-ostree install --idempotent -y plymouth-plugin-script
    fi

    sudo rm -rf "$dir/lumikill"
    sudo install -d -m 755 "$dir/lumikill"
    sudo install -m 644 "$tmp"/lumikill/* "$dir/lumikill/"
    # Garde les autres réglages, remplace seulement le thème
    { cat "$conf" 2>/dev/null || true; } | awk '
        /^[[:space:]]*Theme(Dir)?[[:space:]]*=/ { next }
        { print }
        /^\[Daemon\]/ && !fait { print "Theme=lumikill\nThemeDir='"$dir"'"; fait = 1 }
        END { if (!fait) print "[Daemon]\nTheme=lumikill\nThemeDir='"$dir"'" }' >"$tmp/conf"
    sudo install -m 644 "$tmp/conf" "$conf"
    if command -v restorecon >/dev/null; then sudo restorecon -RF /etc/plymouth; fi

    if ! sudo rpm-ostree initramfs --enable "${args[@]}"; then
        echo "Image de démarrage non refabriquée : retour à l'écran d'origine." >&2
        atomique --remove || echo "Retour incomplet : relance plymouth/install.sh --remove." >&2
        return 1
    fi
    sudo touch "$state/complet"
    echo "Écran de démarrage installé : visible après un redémarrage."
}
if [[ -e /run/ostree-booted ]]; then
    atomique "$@"
    exit
fi

command -v plymouth-set-default-theme >/dev/null || { echo "plymouth n'est pas installé." >&2; exit 1; }

rebuild() {
    # Limine garde ses propres entrées : mkinitcpio seul ne les met pas à jour
    if command -v limine-mkinitcpio >/dev/null; then sudo limine-mkinitcpio
    elif command -v mkinitcpio >/dev/null; then sudo mkinitcpio -P
    elif command -v dracut-rebuild >/dev/null; then sudo dracut-rebuild
    elif command -v dracut >/dev/null; then sudo dracut --regenerate-all --force
    else echo "Aucun outil connu pour reconstruire l'image de démarrage." >&2; return 1
    fi
}

current="$(plymouth-set-default-theme)"

previous() {
    local old
    old="$(cat "$saved" 2>/dev/null || true)"
    [[ -n "$old" && "$old" != lumikill && -d "/usr/share/plymouth/themes/$old" ]] || old=bgrt
    echo "$old"
}

if [[ "${1:-}" == --remove ]]; then
    if [[ "$current" != lumikill ]]; then   # autre thème choisi depuis : on le garde
        sudo rm -rf "$theme" "$saved"
        echo "Fichiers de lumikill retirés, « $current » reste en place."
        exit 0
    fi
    old="$(previous)"
    sudo plymouth-set-default-theme "$old"
    rebuild
    sudo rm -rf "$theme" "$saved"
    echo "Écran de démarrage remis sur « $old »."
    exit 0
fi

if [[ "$current" == lumikill ]] && diff -rq "$here/lumikill" "$theme" >/dev/null 2>&1; then
    echo "Écran de démarrage déjà à jour."
    exit 0
fi

# sudo suivrait un lien et rendrait sa cible lisible par tous
if [[ -n "$(find "$here/lumikill" ! -type f ! -path "$here/lumikill")" ]]; then
    echo "plymouth/lumikill ne doit contenir que des fichiers ordinaires." >&2
    exit 1
fi

if [[ "$current" != lumikill ]]; then
    sudo install -d -m 755 "${saved%/*}"
    echo "$current" | sudo tee "$saved" >/dev/null
fi
sudo rm -rf "$theme"
sudo install -d -m 755 "$theme"
sudo install -m 644 "$here"/lumikill/* "$theme/"
sudo plymouth-set-default-theme lumikill
if ! rebuild; then
    old="$(previous)"
    echo "Reconstruction en échec : nouvel essai avec « $old »." >&2
    sudo plymouth-set-default-theme "$old" || true
    sudo rm -rf "$theme"
    if rebuild; then
        echo "« $old » est remis et l'image de démarrage est reconstruite." >&2
    else
        echo "ATTENTION : l'image de démarrage n'a pas pu être reconstruite. NE PAS REDÉMARRER avant réparation (voir les erreurs ci-dessus, et la place libre dans /boot)." >&2
    fi
    exit 1
fi

grep -qw splash /proc/cmdline || echo "Note : ajoute « splash » à la ligne du noyau pour voir l'écran de démarrage."
echo "Écran de démarrage installé : visible au prochain démarrage."
