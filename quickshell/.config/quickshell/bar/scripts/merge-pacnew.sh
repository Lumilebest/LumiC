#!/bin/bash
# Fusion des .pacnew (bouton "Fusionner"), avec filet de sécurité autour de pacdiff :
#   - copie de chaque fichier concerné avant de commencer
#   - fusion automatique à trois versions (original de l'ancien paquet, en cache /
#     ta version / la nouvelle) ; pacdiff ne sert que pour ce qui reste
#   - après : si un dépôt a disparu ou n'a plus de miroir, la config de pacman
#     est remise comme avant (répondre "O" remplace TA version par celle
#     d'origine : dépôts CachyOS perdus, miroirs tous commentés)
# LUMI_* : chemins remplaçables pour les tests.
conf=${LUMI_PACMAN_CONF:-/etc/pacman.conf}
store=${LUMI_PACNEW_BACKUP:-/var/lib/lumishell/pacnew}
cache=${LUMI_PKG_CACHE:-/var/cache/pacman/pkg}

# dépôts qui ont au moins un miroir
repos() {
  local r c=${1:-$conf}
  for r in $(pacman-conf --config "$c" --repo-list 2>/dev/null); do
    [ -n "$(pacman-conf --config "$c" --repo="$r" Server 2>/dev/null)" ] && echo "$r"
  done | sort
}

# liste faite en root : mêmes fichiers que ceux que pacdiff proposera ensuite
# (dossiers fermés comme /etc/sudoers.d, .pacsave et .pacorig compris)
sudo -v || { echo "✖ Annulé : rien n'a été touché."; exit 1; }
mapfile -t news < <(sudo pacdiff --output 2>/dev/null | grep -E '\.pac(new|orig|save)$')
[ ${#news[@]} -gt 0 ] || { echo "Aucun fichier .pacnew à fusionner."; exit 0; }

files=()
for n in "${news[@]}"; do sudo test -e "${n%.pac*}" && files+=("${n%.pac*}"); done
mapfile -t files < <(printf '%s\n' "${files[@]}" | sort -u | grep .)
bak="$store/$(date +%F_%H-%M-%S)"
before=$(repos)
opts() { pacman-conf --config "$conf" 2>/dev/null | sort; }
opts_before=$(opts)

if [ ${#files[@]} -gt 0 ]; then
  sudo install -d -m 700 "$bak" && sudo cp -a --parents -- "${files[@]}" "${news[@]}" "$bak/" \
    || { echo "✖ Copie de sauvegarde impossible : rien n'a été touché."; exit 1; }
  echo "Copie de tes versions : $bak"
  echo
fi

tmp=$(mktemp -d) || exit 1
trap 'rm -rf -- "$tmp"' EXIT

# Original dont ta version est partie : parmi les anciens paquets en cache,
# celui dont le fichier est le plus proche du tien. Écrit $tmp/base.
find_base() {
  local f=$1 pkg p n d best=
  pkg=$(pacman -Qoq -- "$f" 2>/dev/null | head -1); [ -n "$pkg" ] || return 1
  for p in "$cache/$pkg"-*.pkg.tar.* "${XDG_CACHE_HOME:-$HOME/.cache}/paru/clone/$pkg/$pkg"-*.pkg.tar.*; do
    [ -f "$p" ] || continue
    case "$p" in *.sig|*.part) continue ;; esac
    n=${p##*/}; n=${n%.pkg.tar.*}; n=${n%-*-*-*}      # nom-version-révision-arch
    [ "$n" = "$pkg" ] || continue
    bsdtar -xOqf "$p" "${f#/}" >"$tmp/cand" 2>/dev/null || continue
    cmp -s "$tmp/cand" "$tmp/new" && continue         # déjà la nouvelle version
    d=$(diff "$tmp/cand" "$tmp/mine" | grep -c '^[<>]')
    if [ -z "$best" ] || [ "$d" -lt "$best" ]; then best=$d; cp "$tmp/cand" "$tmp/base"; fi
  done
  [ -n "$best" ]
}

# le résultat est-il utilisable ? (quand un outil sait le vérifier)
valid() {
  case "$1" in
    "$conf") [ -z "$(comm -23 <(echo "$before") <(repos "$tmp/out") | grep .)" ] ;;
    /etc/sudoers|/etc/sudoers.d/*) sudo visudo -cqf "$tmp/out" >/dev/null 2>&1 ;;
    /etc/ssh/sshd_config) sudo sshd -t -f "$tmp/out" >/dev/null 2>&1 ;;
  esac
}

# 0 = réglé ; 1 = à voir à la main (rien n'a été touché)
merge_one() {
  local new=$1 f=${1%.pacnew} a
  echo "── $f"
  case "$f" in
    /etc/passwd|/etc/group|/etc/shadow|/etc/gshadow|/etc/fstab|/etc/crypttab|/etc/pam.d/*)
      echo "   trop sensible pour une fusion automatique (comptes, connexion, disques)"; return 1 ;;
  esac
  sudo test -f "$f" && ! sudo test -L "$f" || { echo "   pas un fichier normal"; return 1; }
  rm -f "$tmp"/{mine,new,base,cand,out}
  sudo cat -- "$f" >"$tmp/mine" && sudo cat -- "$new" >"$tmp/new" || return 1

  if cmp -s "$tmp/mine" "$tmp/new"; then
    sudo rm -f -- "$new" && echo "   ✔ déjà identique"; return
  fi
  case "$f" in */pacman.d/*mirrorlist)   # liste classée pour toi : la nouvelle n'apporte rien
    if grep -qE '^[[:space:]]*Server' "$tmp/mine"; then
      sudo rm -f -- "$new" && echo "   ✔ tes miroirs sont gardés"; return
    fi ;;
  esac
  find_base "$f" || { echo "   version d'origine absente du cache pacman : impossible de savoir qui a changé quoi"; return 1; }
  diff3 -m "$tmp/mine" "$tmp/base" "$tmp/new" >"$tmp/out" 2>/dev/null \
    || { echo "   conflit : toi et la mise à jour avez changé les mêmes lignes"; return 1; }
  valid "$f" || { echo "   le résultat ne passe pas la vérification"; return 1; }
  if cmp -s "$tmp/mine" "$tmp/out"; then
    sudo rm -f -- "$new" && echo "   ✔ rien de nouveau à reprendre, ta version est gardée"; return
  fi
  echo "   tes réglages sont gardés ; la mise à jour ajoute (+) ou retire (-) :"
  diff -U1 "$tmp/mine" "$tmp/out" | tail -n +3 | sed 's/^/   /'
  printf '   Appliquer ? [O/n] '; read -r a || return 1
  case "$a" in ''|o|O|y|Y|oui|OUI) ;; *) return 1 ;; esac
  # cp sur le fichier existant : propriétaire et droits conservés
  sudo cp -- "$tmp/out" "$f" || { sudo cp -a -- "$bak$f" "$f"; echo "   ✖ écriture impossible, remis comme avant"; return 1; }
  sudo rm -f -- "$new" && echo "   ✔ fusionné"
}

left=()
for n in "${news[@]}"; do
  case "$n" in *.pacnew) merge_one "$n" || left+=("$n") ;; *) left+=("$n") ;; esac
done
echo

rc=0
if [ ${#left[@]} -gt 0 ]; then
  echo "${#left[@]} fichier(s) à voir à la main. Pour chacun, pacdiff demande :"
  echo "  V  voir les différences et choisir à la main"
  echo "  S  passer, décider plus tard"
  echo "  R  garder TA version (supprime le .pacnew)"
  echo "  O  REMPLACER ta version par celle d'origine : tes réglages sont perdus"
  echo "Pour pacman.conf et les listes de miroirs (mirrorlist) : R ou V, jamais O."
  echo

  # en root et pas « pacdiff --sudo », qui ne voit pas les dossiers fermés ;
  # sudo vide l'environnement : DIFFPROG est repassé
  if [ -n "$DIFFPROG" ]; then sudo env DIFFPROG="$DIFFPROG" pacdiff; else sudo pacdiff; fi
  rc=$?
else
  echo "✔ Tout est fusionné."
fi

lost=$(comm -23 <(echo "$before") <(repos) | grep .)
if [ -n "$lost" ]; then
  echo
  echo "⚠ Dépôts perdus ou sans miroir après la fusion : $(echo $lost)"
  for f in "${files[@]}"; do
    case "$f" in
      "$conf"|*/pacman.d/*) sudo cp -a -- "$bak$f" "$f" && echo "  remis comme avant : $f" ;;
    esac
  done
  if [ -z "$(comm -23 <(echo "$before") <(repos) | grep .)" ]; then
    echo "✔ Dépôts rétablis."
  else
    echo "✖ Toujours cassé : tes fichiers sont dans $bak"; exit 1
  fi
elif [ "$opts_before" != "$(opts)" ]; then
  echo
  echo "⚠ La configuration de pacman a changé (« < » avant, « > » maintenant) :"
  diff <(echo "$opts_before") <(opts) | grep '^[<>]' | sed 's/^/  /'
  echo "  Anciennes versions : $bak"
fi
exit "$rc"
