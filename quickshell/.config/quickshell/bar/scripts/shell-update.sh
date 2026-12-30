#!/bin/bash
# Mise à jour du shell depuis son dépôt git (services/ShellUpdate.qml).
#   check                      récupère les nouveautés, ne change aucun fichier
#   merge <commit>             avance jusqu'à ce commit (avance rapide seulement)
#   restart <pid> <old> <new>  relance la barre ; si elle ne démarre pas, revient à <old>
# Rien n'est jamais écrasé : git refuse d'avancer si un fichier modifié ici est
# aussi touché par la mise à jour, ou si l'historique a divergé.
export LC_ALL=C GIT_TERMINAL_PROMPT=0
here=$(cd "$(dirname "$0")" && pwd -P)
repo=$(git -C "$here" rev-parse --show-toplevel 2>/dev/null) || { echo repo=0; exit 0; }
g() { git -C "$repo" "$@"; }
state="${XDG_STATE_HOME:-$HOME/.local/state}/lumishell"
bad="$state/shell-update.bad"      # dernière version qui n'a pas démarré
is_locked() { [ "$(timeout 2 hyprctl locked 2>/dev/null)" = true ]; }

fetch() {
  local ssh remote url
  ssh=${GIT_SSH_COMMAND:-$(g config core.sshCommand || echo ssh)}
  remote=$(g config "branch.$(g branch --show-current).remote") || return 1
  GIT_SSH_COMMAND="$ssh -o BatchMode=yes -o ConnectTimeout=10" timeout 60 git -C "$repo" fetch -q "$remote" 2>/dev/null && return
  # pas de clé SSH utilisable : le dépôt est public, lecture en https
  url=$(g remote get-url "$remote")
  case "$url" in
    git@github.com:*) timeout 60 git -C "$repo" fetch -q "https://github.com/${url#git@github.com:}" "+refs/heads/*:refs/remotes/$remote/*" 2>/dev/null ;;
    *) return 1 ;;
  esac
}

case "$1" in
check)
  g rev-parse -q --verify '@{u}' >/dev/null 2>&1 || { echo repo=0; exit 0; }
  echo repo=1
  fetch && echo fetch=1 || echo fetch=0
  up=$(g rev-parse '@{u}')
  echo "local=$(g rev-parse HEAD)"
  echo "remote=$up"
  echo "behind=$(g rev-list --count 'HEAD..@{u}')"
  echo "ahead=$(g rev-list --count '@{u}..HEAD')"
  [ "$(cat "$bad" 2>/dev/null)" = "$up" ] && echo bad=1
  # fichiers modifiés ici ET par la mise à jour
  both=$(comm -12 <({ g diff --name-only HEAD; g ls-files -o --exclude-standard --full-name; } | sort -u) \
                  <(g diff --name-only 'HEAD...@{u}' | sort -u) | grep -c .)
  echo "conflict=$both"
  g log --format='log=%s' -n 5 'HEAD..@{u}'
  ;;
merge)
  is_locked && { echo locked=1; exit 3; }   # recharger la barre ferait tomber l'écran de verrouillage
  old=$(g rev-parse HEAD)
  g merge -q --ff-only --no-autostash "$2" >/dev/null 2>&1 || { echo failed=1; exit 1; }
  echo "old=$old"
  echo "new=$(g rev-parse HEAD)"
  # nouveaux paquets, ou fichiers à lier hors du dossier de la barre
  if g diff --name-only "$old" HEAD | grep -qE '^(paquet[^/]*\.txt|download\.sh|materiel\.sh)$' \
     || g diff --no-renames --name-only --diff-filter=AD "$old" HEAD | grep -qE '^[^/]+/\.' \
        && g diff --no-renames --name-only --diff-filter=AD "$old" HEAD | grep -vqE '^(quickshell|fastfetch)/'; then
    echo need=1
  fi
  ;;
restart)
  pid=$2 old=$3 new=$4 need=$5
  mapfile -d '' -t argv <"/proc/$pid/cmdline"
  note() { sleep 2; notify-send -a LumiShell -i software-update-available "$@"; }
  case "${argv[0]##*/}" in qs|quickshell) ;; *) note "Shell mis à jour" "Reconnecte-toi pour utiliser la nouvelle version."; exit 1 ;; esac
  start() {
    while is_locked; do sleep 5; done
    kill "$pid" 2>/dev/null
    for _ in $(seq 50); do [ -e "/proc/$pid" ] || break; sleep 0.1; done
    kill -9 "$pid" 2>/dev/null
    cd "$HOME" || exit 1
    setsid "${argv[@]}" </dev/null >/dev/null 2>&1 &
    pid=$!
    for _ in $(seq "${LUMI_WAIT:-60}"); do
      sleep 1
      [ -e "/proc/$pid" ] || return 1
      # partiel / secours : la barre tourne, mais avec un morceau cassé (voir shell.qml)
      case "$(timeout 3 "${argv[@]}" ipc call shell state 2>/dev/null)" in
        ok) return 0 ;;
        partiel|secours|panne) return 1 ;;
      esac
    done
    return 1
  }
  if start; then
    n=$(g rev-list --count "$old..$new")
    msg=$(g log --format='• %s' -n 4 "$old..$new")
    [ "$need" = 1 ] && msg="$msg
Relance ./download.sh pour les nouveaux paquets ou fichiers."
    note "Shell mis à jour ($n changement$([ "$n" -gt 1 ] && echo s))" "$msg"
  else
    mkdir -p "$state" && echo "$new" >"$bad"
    if [ "$(g rev-parse HEAD)" = "$new" ] && g reset -q --keep "$old"; then
      start
      note -u critical "Mise à jour du shell annulée" "La nouvelle version ne démarrait pas : retour à la précédente."
    fi
  fi
  ;;
esac
