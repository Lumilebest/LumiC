#!/bin/sh
# Exécuté DANS le terminal. usage : update-session.sh "<commande>" "<titre>" [upgrade|install|light]
# Garde-fous avant/pendant la mise à jour :
#   - un seul verrou (impossible de lancer deux mises à jour en même temps)
#   - blocage veille / extinction pendant l'opération (systemd-inhibit)
#   - batterie faible, disque presque plein, db.lck, CheckSpace désactivé
#   - rappel de redémarrage si le noyau a changé

cmd=$1
title=${2:-Mise à jour}
mode=${3:-upgrade}

# Fermer le terminal ne doit pas tuer la mise à jour en cours : tout ce script
# passe par un relais de terminal (pty-keep.py, qui explique pourquoi).
if [ "$mode" != light ] && [ -z "$LUMI_PTY" ]; then
  keep="$(dirname "$0")/pty-keep.py"
  if python3 -I -c 'import fcntl, pty, select, termios, tty' 2>/dev/null && [ -r "$keep" ]; then
    [ -d "$XDG_RUNTIME_DIR" ] && export LUMI_LOG="$XDG_RUNTIME_DIR/lumishell-update.$$.log"
    LUMI_PTY=1 exec python3 -I "$keep" sh "$0" "$@"
  fi
  echo "⚠ python3 indisponible : ne ferme pas cette fenêtre pendant l'opération."
fi
unset LUMI_PTY
log=$LUMI_LOG; unset LUMI_LOG
[ -z "$log" ] || trap 'rm -f -- "$log"' EXIT
trap '' HUP

pause() { printf '\nAppuie sur Entrée pour fermer... '; read _; }
ask() {
  printf '%s [o/N] ' "$1"; read a
  case "$a" in o|O|y|Y|oui|OUI|yes) return 0 ;; esac
  return 1
}
# Résultat lu par update-probe.sh, puis verrou rendu : l'interface sait tout de
# suite que c'est fini, sans attendre qu'on ferme le terminal.
result="$XDG_RUNTIME_DIR/lumishell-update.result"
locked=0
finish() {
  [ "$locked" = 1 ] || return 0
  why=
  if [ "$1" != 0 ] && [ -r "$log" ]; then
    sleep 0.3   # le relais finit d'écrire l'affichage
    why=$(python3 -I "$(dirname "$0")/update-why.py" "$log" 2>/dev/null | head -1)
    [ -z "$why" ] || printf '\n→ Cause : %s\n' "$why"
  fi
  printf 'rc=%s\nend=%s\nwhy=%s\n' "$1" "$(date +%s)" "$why" >"$result"
  exec 9>&-
}
abort() { echo; echo "✖ $1"; finish 1; pause; exit 1; }

echo "== $title =="

# verrou et résultat : jamais dans /tmp, où un autre compte peut les préparer
[ -d "$XDG_RUNTIME_DIR" ] || abort "XDG_RUNTIME_DIR est absent : session incomplète, rien n'a été lancé."

# --- verrou unique (tenu par ce shell ; -w 3 tolère une sonde de l'interface au même instant) ---
if command -v flock >/dev/null 2>&1; then
  lock="$XDG_RUNTIME_DIR/lumishell-update.lock"
  exec 9>"$lock"
  flock -w 3 9 || abort "Une autre mise à jour est déjà en cours — rien n'a été lancé."
  locked=1
  rm -f -- "$result"
fi

if [ "$mode" = upgrade ] || [ "$mode" = install ]; then
  # --- base de données verrouillée ---
  if [ -e /var/lib/pacman/db.lck ]; then
    if pgrep -x pacman >/dev/null 2>&1 || pgrep -x paru >/dev/null 2>&1 || pgrep -x yay >/dev/null 2>&1; then
      abort "pacman/paru/yay tourne déjà ailleurs — attends qu'il ait fini."
    fi
    abort "db.lck présent mais aucun pacman actif : une mise à jour précédente a été interrompue.
   Ne relance rien à la volée. Vérifie d'abord avec : pgrep -a pacman
   puis, si rien ne tourne : sudo rm /var/lib/pacman/db.lck et relance la mise à jour complète."
  fi

  # --- batterie ---
  for b in /sys/class/power_supply/BAT*; do
    [ -r "$b/status" ] || continue
    st=$(cat "$b/status" 2>/dev/null); cap=$(cat "$b/capacity" 2>/dev/null)
    case "$cap" in ''|*[!0-9]*) cap=100 ;; esac
    if [ "$st" = Discharging ] && [ "$cap" -lt 40 ]; then
      echo "⚠ Sur batterie à ${cap}% : une coupure en pleine mise à jour peut casser le système."
      ask "Continuer quand même ?" || abort "Annulé — branche le chargeur puis relance."
    fi
  done

  # --- espace disque (2 Gio minimum sur / et /var, plus les paquets à copier) ---
  need=2097152
  extra=$(du -sk "${XDG_CACHE_HOME:-$HOME/.cache}/lumishell/pkg" 2>/dev/null | cut -f1)
  case "$cmd" in *-Syu*|*-Syyu*|*-Su\ *|*-Su) need=$((need + ${extra:-0})) ;; esac
  for p in / /var; do
    avail=$(df -Pk "$p" 2>/dev/null | awk 'NR==2{print $4}')
    case "$avail" in ''|*[!0-9]*) continue ;; esac
    if [ "$avail" -lt "$need" ]; then
      echo "⚠ Moins de $((need / 1024)) Mo libres sur $p ($((avail / 1024)) Mo)."
      ask "Continuer quand même ?" || abort "Annulé — libère de la place (pacman -Sc, journaux…)."
    fi
  done

  # /boot séparé et presque plein : l'image du nouveau noyau serait tronquée
  if mountpoint -q /boot 2>/dev/null; then
    avail=$(df -Pk /boot 2>/dev/null | awk 'NR==2{print $4}')
    case "$avail" in ''|*[!0-9]*) avail=999999 ;; esac
    if [ "$avail" -lt 102400 ]; then
      echo "⚠ Plus que $((avail / 1024)) Mo libres sur /boot : un nouveau noyau peut ne pas tenir et le PC ne plus démarrer."
      ask "Continuer quand même ?" || abort "Annulé — supprime d'anciens noyaux ou instantanés de /boot."
    fi
  fi

  grep -qE '^[[:space:]]*CheckSpace' /etc/pacman.conf 2>/dev/null \
    || echo "⚠ CheckSpace est désactivé dans /etc/pacman.conf : pacman ne vérifie pas l'espace disque."
fi

# --- paquets pré-téléchargés en arrière-plan (prefetch-updates.sh) ---
# Copiés dans le cache système : pacman ne retélécharge que ce qui manque
# et revérifie leurs signatures avant l'installation.
pre="${XDG_CACHE_HOME:-$HOME/.cache}/lumishell/pkg"
case "$cmd" in
  *-Syu*|*-Syyu*|*-Su\ *|*-Su)
    rm -f -- "$pre"/*.part   # partiels : pacman reprend la main sur ceux-là
    find "$pre" -maxdepth 1 -type l -delete 2>/dev/null   # root ne suit aucun lien de ce dossier
    set -- "$pre"/*.pkg.tar.*
    if [ -e "$1" ]; then
      n=$(ls "$pre"/*.pkg.tar.* 2>/dev/null | grep -vc '\.sig$')
      mo=$(du -cm "$pre"/*.pkg.tar.* 2>/dev/null | tail -1 | cut -f1)
      echo "→ $n paquet(s) déjà téléchargé(s) en arrière-plan (${mo} Mo) : copie dans le cache pacman"
      if sudo cp -nP -- "$pre"/*.pkg.tar.* /var/cache/pacman/pkg/; then
        rm -f -- "$pre"/*.pkg.tar.*
      else
        echo "⚠ Copie impossible : pacman téléchargera ces paquets lui-même."
      fi
      echo
    fi
    ;;
esac

echo "\$ $cmd"
echo

if command -v systemd-inhibit >/dev/null 2>&1 \
   && systemd-inhibit --what=sleep:shutdown --who=LumiShell --why=test --mode=block true >/dev/null 2>&1; then
  systemd-inhibit --what=sleep:shutdown --who="LumiShell" \
    --why="$title en cours — ne pas interrompre" --mode=block sh -c "$cmd" 9>&-
else
  echo "⚠ Inhibiteur de veille/extinction indisponible : ne mets pas le PC en veille pendant l'opération."
  sh -c "$cmd" 9>&-   # fd 9 fermé : un démon lancé par la commande ne garde pas le verrou
fi
rc=$?
finish "$rc"

echo
if [ "$rc" -eq 0 ]; then
  echo "✔ Terminé."
else
  echo "✖ Terminé avec une erreur (code $rc) — lis les messages ci-dessus AVANT de redémarrer."
fi
if [ "$mode" != light ] && [ ! -d "/usr/lib/modules/$(uname -r)" ]; then
  echo "⚠ Le noyau a été mis à jour : redémarre dès que possible (modules du noyau actuel supprimés)."
fi
pause
exit "$rc"
