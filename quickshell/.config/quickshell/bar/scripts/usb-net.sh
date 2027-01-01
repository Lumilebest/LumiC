#!/bin/bash
# Cartes réseau branchées en USB : partage de connexion d'un téléphone, clé 4G,
# adaptateur Ethernet. Pour NetworkManager ce sont toutes des cartes filaires.
#   usb-net.sh   ->  {"enp0s20f0u3":{"name":"Pixel 7","phone":true}, …}
# SYSFS : autre racine que /sys, pour les essais.
export LC_ALL=C.UTF-8
sys=${SYSFS:-/sys}

# fabricants de téléphones ; les pilotes cdc_* servent aussi à des adaptateurs
vendors=" 18d1 04e8 2717 22b8 12d1 22d9 2a70 2d95 0fce 1004 0bb4 0e8d 2ae5 2e04 1bbb 339b 05ac "

# Texte fourni par l'appareil, donc pas fiable : ni balises ni caractères de contrôle
clean() { head -c 200 "$1" 2>/dev/null | tr -d '\000-\037<>&' | tr '_' ' ' | head -c 60; }

for net in "$sys"/class/net/*; do
  [ -e "$net/device" ] || continue
  dir=$(readlink -f "$net/device")
  # remonte de l'interface USB jusqu'à l'appareil, le premier qui a un idVendor
  while [ "$dir" != / ] && [ ! -e "$dir/idVendor" ]; do dir=$(dirname "$dir"); done
  [ -e "$dir/idVendor" ] || continue
  [ ! -e "$net/wireless" ] && [ ! -e "$net/phy80211" ] || continue   # clé Wi-Fi

  driver=$(basename "$(readlink -f "$net/device/driver")")
  phone=false
  case $driver in
    ipheth|rndis_host) phone=true ;;
    cdc_*) [[ $vendors == *" $(<"$dir/idVendor") "* ]] && phone=true ;;
  esac
  name=$(clean "$dir/product")
  [ -n "$name" ] || name=$(clean "$dir/manufacturer")
  jq -nc --arg i "${net##*/}" --arg n "$name" --argjson p "$phone" '{($i): {name: $n, phone: $p}}'
done | jq -sc 'add // {}'
