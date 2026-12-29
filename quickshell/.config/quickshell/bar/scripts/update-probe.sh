#!/bin/sh
# Sonde appelée toutes les 2 s par UpdatesX pendant une mise à jour.
#   usage : update-probe.sh <offset>
# - lock=busy|free : verrou tenu par update-session.sh (et pacman) ou pas
# - rc / end : code et heure de fin de la dernière opération terminée
# - size : taille actuelle de /var/log/pacman.log (offset de départ si <offset> = -1)
# - done / last / phase : progression lue dans pacman.log depuis <offset>
#   (pacman ne journalise pas les téléchargements : avant "transaction
#   started", on est en synchronisation / téléchargement)

log=/var/log/pacman.log
off=${1:--1}

if command -v flock >/dev/null 2>&1 && [ -d "$XDG_RUNTIME_DIR" ]; then
  flock -n "$XDG_RUNTIME_DIR/lumishell-update.lock" true && echo lock=free || echo lock=busy
else
  echo lock=free
fi
cat "$XDG_RUNTIME_DIR/lumishell-update.result" 2>/dev/null
size=$(stat -c %s "$log" 2>/dev/null || echo 0)
echo "size=$size"
[ "$off" -ge 0 ] 2>/dev/null || exit 0
[ "$size" -ge "$off" ] || off=0   # journal tourné entre-temps

tail -c +"$((off + 1))" "$log" 2>/dev/null | awk '
  /\[PACMAN\] synchronizing/            { phase = "sync" }
  /\[ALPM\] transaction started/        { phase = "install"; started = 1 }
  /\[ALPM\] (upgraded|installed|reinstalled|downgraded) / {
      done++; n = $0; sub(/.*\] (upgraded|installed|reinstalled|downgraded) /, "", n); sub(/ .*/, "", n); last = n }
  /\[ALPM\] running .*\.hook/          { if (started) phase = "hooks" }   # sinon : hooks lancés avant la transaction
  /\[ALPM\] transaction completed/      { phase = "done" }
  /\[PACMAN\] Running/                 { started = 0 }
  /\[ALPM\] transaction failed/         { phase = "failed" }
  END { printf "done=%d\nlast=%s\nphase=%s\n", done, last, phase }'
