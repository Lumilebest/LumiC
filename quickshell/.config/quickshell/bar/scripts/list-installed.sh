#!/bin/sh
# Paquets installés, pour l'onglet "Installés" du module Mises à jour
# (services/PkgManager.qml). Une ligne par paquet, séparée par des tabulations :
#   source  nom  version  taille(octets)  date(epoch)  explicite(0/1)  requis_par(nb)  installation  description
#   source = repo | aur (paquet étranger : AUR ou installé à la main) | flatpak
#   installation = "" (pacman) | system | user (flatpak)

export LC_ALL=C
ostree=0; [ -e /run/ostree-booted ] && ostree=1   # Bazzite : pas de pacman
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT

if [ "$ostree" = 1 ]; then
  sh "$(dirname "$0")/pkg-ostree.sh" list
else

# lectures en parallèle : l'attente est celle de la plus lente
pacman -Qqm >"$tmp/foreign" 2>/dev/null &
pacman -Qqe >"$tmp/explicit" 2>/dev/null &
{

if command -v expac >/dev/null 2>&1; then
  # %m = taille installée (octets), %l = date d'installation, %N = requis par
  expac --timefmt=%s '%n\t%v\t%m\t%l\t%N\t%d' -l ' ' 2>/dev/null
else
  # repli sans expac : pacman -Qi (pas de date exploitable)
  pacman -Qi 2>/dev/null | awk '
    function bytes(v, u) { return u == "KiB" ? v * 1024 : u == "MiB" ? v * 1048576 : u == "GiB" ? v * 1073741824 : v }
    /^Name /            { n = substr($0, index($0, ":") + 2) }
    /^Version /         { v = substr($0, index($0, ":") + 2) }
    /^Description /     { d = substr($0, index($0, ":") + 2) }
    /^Required By /     { r = substr($0, index($0, ":") + 2); if (r == "None") r = "" }
    /^Installed Size /  { split(substr($0, index($0, ":") + 2), s, " "); sz = bytes(s[1], s[2]) }
    /^$/ && n != ""     { printf "%s\t%s\t%d\t0\t%s\t%s\n", n, v, sz, r, d; n = "" }'
fi
} >"$tmp/all" &
wait
[ -s "$tmp/all" ] || { echo "base de pacman illisible" >&2; exit 1; }

awk -F '\t' -v OFS='\t' '
  FILENAME == ARGV[1] { f[$0] = 1; next }
  FILENAME == ARGV[2] { e[$0] = 1; next }
  { req = ($5 == "" ? 0 : split($5, x, " "))
    gsub(/\t/, " ", $6)
    print (($1 in f) ? "aur" : "repo"), $1, $2, $3 + 0, $4 + 0, (($1 in e) ? 1 : 0), req, "", $6 }' \
  "$tmp/foreign" "$tmp/explicit" "$tmp/all"

fi

if command -v flatpak >/dev/null 2>&1; then
  # taille lisible ("1.4 MB") convertie en octets ; une app est toujours "explicite"
  flatpak list --app --columns=application,version,size,installation,name,description 2>/dev/null | awk -F '\t' -v OFS='\t' '
    function bytes(s,   v, u) { v = s + 0; u = s; gsub(/[^A-Za-z]/, "", u)
      return u ~ /^k/ ? v * 1000 : u ~ /^M/ ? v * 1e6 : u ~ /^G/ ? v * 1e9 : v }
    NF >= 4 { gsub(/,/, ".", $3); d = $5 ($6 != "" ? " — " $6 : "")
              print "flatpak", $1, $2, int(bytes($3)), 0, 1, 0, $4, d }'
fi
exit 0
