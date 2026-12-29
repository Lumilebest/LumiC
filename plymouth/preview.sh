#!/bin/bash
# Aperçu du thème dans une fenêtre, avec le vrai moteur Plymouth, sans rien
# installer ni redémarrer (bac à sable : aucun droit root).
#   ./preview.sh [boot|shutdown|reboot|password] [secondes]
set -euo pipefail
here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
mode="${1:-boot}" secs="${2:-9}"
case "$mode" in boot|shutdown|reboot|password) ;; *) echo "Mode inconnu : $mode" >&2; exit 2 ;; esac
[[ "$secs" =~ ^[0-9]+$ ]] || { echo "Durée en secondes entières : $secs" >&2; exit 2; }
[[ -n "${DISPLAY:-}" ]] || { echo "Aucun affichage X (XWayland)." >&2; exit 1; }
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cp -r "$here/lumikill" "$tmp/"
[[ -r "${XAUTHORITY:-}" ]] && cp "$XAUTHORITY" "$tmp/xauth"

unshare -rmn --pid --fork --kill-child bash -s "$tmp" "$mode" "$secs" <<'IN'
set -e
tmp=$1 mode=$2 secs=$3
mount -t proc proc /proc
mount -t tmpfs tmpfs /usr/share/plymouth/themes
cp -r "$tmp/lumikill" /usr/share/plymouth/themes/
mount -t tmpfs tmpfs /etc/plymouth
printf '[Daemon]\nTheme=lumikill\nShowDelay=0\n' >/etc/plymouth/plymouthd.conf
mount -t tmpfs tmpfs /run
if [ -f "$tmp/xauth" ]; then export XAUTHORITY="$tmp/xauth"; fi
export GDK_BACKEND=x11
pmode=$mode; if [ "$mode" = password ]; then pmode=boot; fi
script -qec "plymouthd --no-daemon --debug --debug-file='${LUMIKILL_LOG:-/dev/null}' --mode=$pmode --no-boot-log --kernel-command-line='quiet splash' --pid-file=/run/p.pid" /dev/null </dev/null >/dev/null 2>&1 &
sleep 1
plymouth --ping || { echo "plymouthd n'a pas démarré (détails : LUMIKILL_LOG=/tmp/lumikill.log)." >&2; exit 1; }
plymouth show-splash
if [ "$mode" = password ]; then
    plymouth ask-for-password --prompt=Disque >/dev/null &
elif [ "$mode" = boot ]; then
    for i in $(seq $((secs * 4))); do plymouth update --status="etape$i"; sleep 0.25; done
fi
[ "$mode" = boot ] || sleep "$secs"
plymouth quit
sleep 0.3
IN
