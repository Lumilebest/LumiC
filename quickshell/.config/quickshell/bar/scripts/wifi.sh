#!/bin/bash
# Wi-Fi « particuliers », hors de portée de Quickshell.Networking : entreprise
# (802.1X / eduroam), réseaux masqués, WEP, et réglages d'un profil enregistré.
#
#   wifi.sh connect        champs « clé=valeur » sur stdin, un par ligne
#   wifi.sh get <ssid>     affiche les réglages du profil enregistré
#   wifi.sh set <ssid>     applique autoconnect / metered / mac / dns (stdin)
#
# Les secrets arrivent par stdin et repartent par stdin vers l'éditeur de
# nmcli : jamais en argument, donc jamais visibles dans `ps`.
# Échec : code 1 et message en français sur stderr.
export LC_ALL=C.UTF-8

die() { echo "$1" >&2; exit 1; }
command -v nmcli >/dev/null || die "nmcli est introuvable."

declare -A f
read_fields() {
  local l
  while IFS= read -r l; do
    [[ $l == *=* ]] && f[${l%%=*}]=${l#*=}
  done
}

# UUID des profils Wi-Fi de ce SSID, le profil actif en premier
uuids_for() {
  local uuid type active
  nmcli -t -f UUID,TYPE,ACTIVE connection show | sort -t: -k3,3r |
    while IFS=: read -r uuid type active; do
      [[ $type == 802-11-wireless ]] || continue
      [[ $(nmcli -e no -g 802-11-wireless.ssid connection show uuid "$uuid") == "$1" ]] && echo "$uuid"
    done
}

prop() { nmcli -e no -g "$2" connection show uuid "$1"; }

read_opts() {
  local d4 d6
  d4=$(prop "$1" ipv4.dns); d6=$(prop "$1" ipv6.dns)
  echo "autoconnect=$(prop "$1" connection.autoconnect)"
  echo "metered=$(prop "$1" connection.metered)"
  echo "mac=$(prop "$1" 802-11-wireless.cloned-mac-address)"
  echo "dns=$(echo ${d4//,/ } ${d6//,/ })"
}

# Champs absents = inchangés
write_opts() {
  local uuid=$1 a=() d d4="" d6="" ign=no
  [[ -v f[autoconnect] ]] && a+=(connection.autoconnect "${f[autoconnect]}")
  [[ -v f[metered] ]] && a+=(connection.metered "${f[metered]}")
  [[ -v f[mac] ]] && a+=(802-11-wireless.cloned-mac-address "${f[mac]}")
  if [[ -v f[dns] ]]; then
    for d in ${f[dns]//[,;]/ }; do
      if [[ $d == *:* ]]; then d6+="$d "; else d4+="$d "; fi
      ign=yes
    done
    a+=(ipv4.dns "${d4% }" ipv4.ignore-auto-dns $ign ipv6.dns "${d6% }" ipv6.ignore-auto-dns $ign)
  fi
  ((${#a[@]})) || return 0
  nmcli connection modify uuid "$uuid" "${a[@]}" 2>&1
}

cmd_connect() {
  read_fields
  local ssid=${f[ssid]} sec=${f[security]} secret=${f[secret]} secret_prop="" old=() auto=yes out uuid a
  [[ -n $ssid ]] || die "Nom du réseau manquant."
  # l'éditeur de nmcli retire les espaces en bordure : le dire plutôt que
  # d'enregistrer un mot de passe différent de celui saisi
  [[ $secret == [[:space:]]* || $secret == *[[:space:]] ]] &&
    die "Les mots de passe commençant ou finissant par un espace ne sont pas pris en charge."

  # autoconnect=no le temps de l'essai : NetworkManager ne doit pas activer
  # le profil de lui-même avant que le secret y soit
  a=(autoconnect no)
  [[ ${f[hidden]} == yes ]] && a+=(802-11-wireless.hidden yes)

  case $sec in
    open) ;;
    psk) a+=(wifi-sec.key-mgmt wpa-psk); secret_prop=wifi-sec.psk ;;
    sae) a+=(wifi-sec.key-mgmt sae); secret_prop=wifi-sec.psk ;;
    wep) a+=(wifi-sec.key-mgmt none); secret_prop=wifi-sec.wep-key0 ;;
    eap | eap192)
      if [[ $sec == eap192 ]]; then a+=(wifi-sec.key-mgmt wpa-eap-suite-b-192)
      else a+=(wifi-sec.key-mgmt wpa-eap); fi
      a+=(802-1x.eap "${f[eap]}" 802-1x.identity "${f[identity]}")
      if [[ ${f[eap]} == tls ]]; then
        local cert=${f[cert]/#\~\//$HOME/} key=${f[key]/#\~\//$HOME/}
        [[ -r $cert ]] || die "Certificat client illisible : $cert"
        [[ -r $key ]] || die "Clé privée illisible : $key"
        # nmcli lit « clé [mot de passe] » : espaces du chemin à échapper
        key=${key//\\/\\\\}
        a+=(802-1x.client-cert "$cert" 802-1x.private-key "${key// /\\ }")
        secret_prop=802-1x.private-key-password
      else
        a+=(802-1x.phase2-auth "${f[phase2]}")
        [[ -n ${f[anonymous]} ]] && a+=(802-1x.anonymous-identity "${f[anonymous]}")
        secret_prop=802-1x.password
      fi
      # sans domaine, n'importe quel certificat public passerait pour le serveur
      [[ ${f[ca]} == system && -z ${f[domain]} ]] &&
        die "Indiquez le domaine du serveur (ex. universite.fr) : sans lui, un faux point d'accès pourrait récupérer vos identifiants."
      case ${f[ca]} in
        system) a+=(802-1x.system-ca-certs yes) ;;
        file)
          local ca=${f[cafile]/#\~\//$HOME/}
          [[ -r $ca ]] || die "Certificat d'autorité illisible : $ca"
          a+=(802-1x.ca-cert "$ca") ;;
      esac
      [[ ${f[ca]} != none && -n ${f[domain]} ]] && a+=(802-1x.domain-suffix-match "${f[domain]}")
      ;;
    *) die "Type de sécurité inconnu : $sec" ;;
  esac

  # Nouveaux identifiants d'un réseau connu : l'essai se fait sur une copie du
  # profil (IP fixe, réseau masqué, priorité… gardés), et l'ancien n'est
  # supprimé qu'une fois la copie connectée.
  if [[ ${f[replace]} == yes ]]; then
    mapfile -t old < <(uuids_for "$ssid")
  fi
  if ((${#old[@]})); then
    auto=$(prop "${old[0]}" connection.autoconnect)
    out=$(nmcli connection clone uuid "${old[0]}" "$ssid" 2>&1) || die "Copie du profil impossible : ${out#Error: }"
  else
    out=$(nmcli connection add type wifi con-name "$ssid" ssid "$ssid" "${a[@]}" 2>&1) || die "Réglages refusés : ${out#Error: }"
  fi
  uuid=$(grep -oE '[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}' <<<"$out" | tail -1)
  [[ -n $uuid ]] || die "Profil créé mais introuvable."
  # tout échec ou interruption retire le profil d'essai
  trap 'nmcli connection delete uuid "$uuid" >/dev/null 2>&1' EXIT
  trap 'exit 1' INT TERM HUP
  if ((${#old[@]})); then
    out=$(nmcli connection modify uuid "$uuid" remove 802-11-wireless-security remove 802-1x "${a[@]}" 2>&1) ||
      die "Réglages refusés : ${out#Error: }"
  fi

  if [[ -n $secret_prop && -n $secret ]]; then
    out=$(printf 'set %s %s\nsave persistent\nquit\n' "$secret_prop" "$secret" |
      nmcli connection edit uuid "$uuid" 2>&1)
    # `out` contient le secret : ne jamais l'afficher
    grep -q '^Error' <<<"$out" && die "Mot de passe refusé : format ou longueur invalide."
  fi

  if ! out=$(nmcli -w 40 connection up uuid "$uuid" 2>&1); then
    case $out in
      *[Ss]ecrets*) die "Connexion à $ssid impossible — identifiants incorrects ou refusés." ;;
      *"could not be found"* | *"No suitable device"*) die "Connexion à $ssid impossible — réseau introuvable." ;;
      *[Tt]imeout*) die "Connexion à $ssid impossible — délai dépassé (identifiants, certificat ou portée)." ;;
      *"IP configuration"*) die "Connexion à $ssid impossible — aucune adresse IP reçue." ;;
      *) die "Connexion à $ssid impossible — vérifiez les identifiants et le certificat." ;;
    esac
  fi
  trap - EXIT

  ((${#old[@]})) && nmcli connection delete uuid "${old[0]}" >/dev/null 2>&1
  f=([autoconnect]=${auto:-yes})
  write_opts "$uuid" >/dev/null || die "Connecté à $ssid, mais la connexion automatique n'a pas pu être réglée."
  return 0
}

cmd_get() {
  local uuid
  uuid=$(uuids_for "$1" | head -1)
  [[ -n $uuid ]] || die "Aucun profil enregistré pour $1."
  read_opts "$uuid"
}

cmd_set() {
  local uuid out dev
  read_fields
  uuid=$(uuids_for "$1" | head -1)
  [[ -n $uuid ]] || die "Aucun profil enregistré pour $1."
  # DNS inchangé : ne pas toucher au choix « ignorer le DNS reçu » du profil
  [[ -v f[dns] && $(read_opts "$uuid" | sed -n 's/^dns=//p') == "${f[dns]}" ]] && unset 'f[dns]'
  out=$(write_opts "$uuid") || die "Réglages refusés : ${out#Error: }"
  # Réseau actif : à chaud si possible, sinon (adresse MAC) reconnexion
  dev=$(nmcli -t -f UUID,DEVICE connection show --active | sed -n "s/^$uuid://p")
  [[ -z $dev ]] && return 0
  nmcli device reapply "$dev" >/dev/null 2>&1 && return 0
  nmcli -w 40 connection up uuid "$uuid" >/dev/null 2>&1 ||
    die "Réglages enregistrés, mais la reconnexion à $1 a échoué."
}

case $1 in
  connect) cmd_connect ;;
  get) cmd_get "$2" ;;
  set) cmd_set "$2" ;;
  *) die "usage : wifi.sh connect | get <ssid> | set <ssid>" ;;
esac
