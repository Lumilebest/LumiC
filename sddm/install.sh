#!/bin/bash
# Installe le thème SDDM LumiShell et le rend actif. À relancer après une
# modification des .qml ; inutile pour les réglages et les couleurs.
#   ./install.sh            installe
#   ./install.sh --remove   revient au thème par défaut de SDDM
set -euo pipefail

here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
theme=/usr/share/sddm/themes/lumishell
new=/usr/share/sddm/themes/.lumishell.new
old=/usr/share/sddm/themes/.lumishell.old
font=/usr/local/share/fonts/lumishell   # SDDM ne voit pas ~/.local/share/fonts
data=/var/lib/lumishell-sddm
dropin=/etc/sddm.conf.d/zz-lumishell.conf
me="$(id -un)"

[[ $EUID -ne 0 ]] || { echo "À lancer en utilisateur normal (sudo est demandé au besoin)." >&2; exit 1; }

if [[ "${1:-}" == --remove ]]; then
    # le réglage d'abord : jamais de thème actif sans ses fichiers
    sudo rm -rf "$dropin" "$theme" "$new" "$old" "$data" "$font"
    echo "Thème LumiShell retiré."
    exit 0
fi

# sudo suivrait un lien et rendrait sa cible lisible par tous
ttf="$here/../fonts/.local/share/fonts/manrope/Manrope[wght].ttf"
if [[ -L "$ttf" || -n "$(find "$here/lumishell" ! -type f ! -path "$here/lumishell")" ]]; then
    echo "sddm/lumishell ne doit contenir que des fichiers ordinaires." >&2
    exit 1
fi
if [[ -e "$data" ]]; then
    # ancienne installation : dossier à l'utilisateur ; nouvelle : à root
    owner="$(stat -c %U "$data")"
    [[ "$owner" != root ]] || owner="$(stat -c %U "$data/theme.conf.user" 2>/dev/null || echo "$me")"
    [[ "$owner" == "$me" ]] || { echo "Écran de connexion déjà géré par « $owner » : $data" >&2; exit 1; }
fi

# Tout est préparé à côté : le thème en place reste entier jusqu'à l'échange.
sudo rm -rf "$new"
sudo install -d -m 755 "$new" "$font" /etc/sddm.conf.d
sudo install -m 644 "$here"/lumishell/* "$new/"
for f in "$here"/lumishell/*; do cmp -s "$f" "$new/${f##*/}" || { echo "Copie incomplète : ${f##*/}" >&2; exit 1; }; done
sudo install -m 644 "$ttf" "$font/Manrope.ttf"
sudo fc-cache "$font"

# Le shell écrit couleurs, fond et réglages dans ces trois fichiers. Le dossier
# est à root : ni lien ni tube nommé à leur place (il bloquerait la connexion).
# Lus par le QML, sous le compte sddm, jamais par le démon SDDM (root).
if [[ -e "$data" && "$(stat -c %U "$data")" != root ]]; then sudo rm -rf "$data"; fi
sudo install -d -m 755 "$data"
for f in theme.conf.user wallpaper.jpg wallpaper.key; do
    [[ -e "$data/$f" ]] || sudo install -m 640 -o "$me" -g sddm /dev/null "$data/$f"
done

# Échange ; en cas d'échec, l'ancien thème revient. Sans dossier du tout,
# SDDM prend son thème intégré : la connexion reste possible.
sudo rm -rf "$old"
if [[ -e "$theme" ]]; then sudo mv -T "$theme" "$old"; fi
if ! sudo mv -T "$new" "$theme"; then
    if [[ -e "$old" ]]; then sudo mv -T "$old" "$theme"; fi
    echo "Échange impossible : ancien thème remis." >&2
    exit 1
fi
sudo rm -rf "$old"

"$here/sync-now.sh" || echo "Réglages non recopiés : valeurs par défaut en attendant le shell." >&2

printf '[Theme]\nCurrent=lumishell\n' | sudo tee "$dropin" >/dev/null
if grep -qsE '^[[:space:]]*Current[[:space:]]*=' /etc/sddm.conf; then
    echo "Attention : /etc/sddm.conf impose un autre thème (Current=), il passe avant celui-ci." >&2
fi
echo "Thème LumiShell installé : visible à la prochaine déconnexion."
