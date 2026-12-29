#!/bin/bash
# Fusion des .pacnew (bouton "Fusionner"), avec filet de sécurité autour de pacdiff :
#   - copie de chaque fichier concerné avant de commencer
#   - après : si un dépôt a disparu ou n'a plus de miroir, la config de pacman
#     est remise comme avant (répondre "O" remplace TA version par celle
#     d'origine : dépôts CachyOS perdus, miroirs tous commentés)
# LUMI_* : chemins remplaçables pour les tests.
conf=${LUMI_PACMAN_CONF:-/etc/pacman.conf}
store=${LUMI_PACNEW_BACKUP:-/var/lib/lumishell/pacnew}

# dépôts qui ont au moins un miroir
repos() {
  local r
  for r in $(pacman-conf --config "$conf" --repo-list 2>/dev/null); do
    [ -n "$(pacman-conf --config "$conf" --repo="$r" Server 2>/dev/null)" ] && echo "$r"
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

echo "${#news[@]} fichier(s) à examiner. Pour chacun, pacdiff demande :"
echo "  V  voir les différences et choisir à la main"
echo "  S  passer, décider plus tard"
echo "  R  garder TA version (supprime le .pacnew)"
echo "  O  REMPLACER ta version par celle d'origine : tes réglages sont perdus"
echo "Pour pacman.conf et les listes de miroirs (mirrorlist) : R ou V, jamais O."
echo

if [ ${#files[@]} -gt 0 ]; then
  sudo install -d -m 700 "$bak" && sudo cp -a --parents -- "${files[@]}" "$bak/" \
    || { echo "✖ Copie de sauvegarde impossible : rien n'a été touché."; exit 1; }
  echo "Copie de tes versions : $bak"
  echo
fi

# en root et pas « pacdiff --sudo », qui ne voit pas les dossiers fermés ;
# sudo vide l'environnement : DIFFPROG est repassé
if [ -n "$DIFFPROG" ]; then sudo env DIFFPROG="$DIFFPROG" pacdiff; else sudo pacdiff; fi
rc=$?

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
