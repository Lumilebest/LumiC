#!/bin/bash
# Installe l'écran de démarrage « lumikill » et reconstruit l'image de
# démarrage. Ne fait rien si le thème en place est déjà à jour.
#   ./install.sh            installe
#   ./install.sh --remove   remet le thème d'avant
set -euo pipefail

here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
theme=/usr/share/plymouth/themes/lumikill
saved=/var/lib/lumishell/plymouth-previous   # thème à remettre avec --remove

[[ $EUID -ne 0 ]] || { echo "À lancer en utilisateur normal (sudo est demandé au besoin)." >&2; exit 1; }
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
# Arch : le mkinitcpio.conf d'origine n'a pas ce hook, et sans lui rien ne s'affiche
if command -v mkinitcpio >/dev/null && ! command -v dracut >/dev/null \
   && ! grep -qsE '^[[:space:]]*HOOKS(\+)?=.*[( ]plymouth[) ]' /etc/mkinitcpio.conf /etc/mkinitcpio.conf.d/*.conf; then
    echo "Écran de démarrage installé, mais PAS encore actif : ajoute « plymouth » après « systemd » (ou « udev ») dans la ligne HOOKS de /etc/mkinitcpio.conf, puis lance « sudo mkinitcpio -P »."
else
    echo "Écran de démarrage installé : visible au prochain démarrage."
fi
