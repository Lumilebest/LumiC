#!/bin/bash
# Appaire puis connecte un appareil Bluetooth : bt-pair.sh <adresse>
#
# BlueZ rejette tout appairage (« Authentication Rejected ») si aucun agent
# n'est enregistré, et Quickshell n'en fournit pas. bluetoothctl en tient un
# ici, le temps de l'opération seulement : le PC n'est pas appairable ensuite.
# Échec : code 1 et message en français sur stderr.
export LC_ALL=C.UTF-8
die() { echo "$1" >&2; exit 1; }
mac=${1^^}
[[ $mac =~ ^([0-9A-F]{2}:){5}[0-9A-F]{2}$ ]] || die "Adresse Bluetooth invalide."
command -v bluetoothctl >/dev/null || die "bluetoothctl est introuvable (paquet bluez-utils)."
has() { timeout 5 bluetoothctl info "$mac" 2>/dev/null | grep -q "^[[:space:]]$1: yes"; }

coproc BT { exec bluetoothctl --agent NoInputNoOutput 2>&1; }
pid=$BT_PID
trap 'kill "$pid" 2>/dev/null' EXIT

err="" sent=0 part="" end=$((SECONDS + 25))
while ((SECONDS < end)); do
  if IFS= read -r -t 1 line <&"${BT[0]}"; then
    line=$part$line part=""
    case $line in
      *"Agent registered"*) ((sent)) || { echo "pair $mac" >&"${BT[1]}"; sent=1; } ;;
      *"Pairing successful"*|*AlreadyExists*) break ;;
      *"PIN code"*|*[Pp]asskey*) err=code; break ;;
      *"Failed to pair"*|*"not available"*) err=$line; break ;;
    esac
  else
    part+=$line   # ligne coupée par le délai : la suite arrive au tour d'après
    [[ -d /proc/$pid ]] || break
    has Paired && break
  fi
done

if ! has Paired; then
  case $err in
    code) die "Cet appareil demande un code : appaire-le avec bluetoothctl dans un terminal." ;;
    *"not available"*) die "Appareil introuvable. Remets-le en mode appairage et relance la recherche." ;;
    *Rejected*|*AuthenticationFailed*) die "L'appareil a refusé l'appairage. Remets-le en mode appairage." ;;
    *) die "Pas de réponse. Vérifie qu'il est proche et en mode appairage." ;;
  esac
fi

timeout 5 bluetoothctl trust "$mac" >/dev/null 2>&1   # se reconnectera seul
for _ in 1 2; do
  timeout 10 bluetoothctl connect "$mac" >/dev/null 2>&1 && exit 0
  sleep 1
done
has Connected || die "Appairé, mais la connexion a échoué. Clique dessus pour réessayer."
