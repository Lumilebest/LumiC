#!/bin/sh
# Vérification des mises à jour — sources lancées EN PARALLÈLE (avant : en série,
# jusqu'à ~70 s dans le pire cas). Sortie en sections ##xxx lues par UpdatesX.qml.
# Codes : checkupdates 0 = MAJ, 2 = rien, 1 = échec (réseau…). Normalisé en rc_*.
#   rc_repo : 0 ok / 1 échec    rc_aur : idem    rc_flatpak : idem

d=$(mktemp -d) || exit 1
trap 'rm -rf "$d"' EXIT
# base temporaire dans le cache : dans /tmp, un autre compte pourrait la préparer
db="${CHECKUPDATES_DB:-${XDG_CACHE_HOME:-$HOME/.cache}/lumishell/checkup-db}"
export CHECKUPDATES_DB="$db"
has() { command -v "$1" >/dev/null 2>&1; }

# --- dépôts officiels ---
(
  if has checkupdates; then
    timeout 180 checkupdates >"$d/repo" 2>/dev/null; r=$?
    [ "$r" = 2 ] && r=0
    # checkupdates cache l'erreur de pacman : on refait la synchro pour la
    # connaître. Si elle passe cette fois, le résultat est bon à prendre.
    if [ "$r" != 0 ] && has fakeroot; then
      if LC_ALL=C timeout 25 fakeroot -- pacman -Sy --disable-sandbox-filesystem --dbpath "$db" \
           --logfile /dev/null >"$d/repo.err" 2>&1; then
        pacman -Qu --dbpath "$db" 2>/dev/null | grep -v '\[.*\]' >"$d/repo"; r=0
      else
        rm -f "$db/db.lck"
        # signature d'une autre version de la base : miroir en pleine synchro
        bad=$(sed -n 's/^error: \([^:]*\): signature from .* is invalid.*/\1/p' "$d/repo.err" | head -1)
        if [ -n "$bad" ]; then echo "sig:$bad" >"$d/repo_err"
        elif grep -q 'failed retrieving file\|Could not resolve' "$d/repo.err"; then echo net >"$d/repo_err"; fi
      fi
    fi
  else
    pacman -Qu >"$d/repo" 2>/dev/null; r=$?
    [ "$r" = 1 ] && r=0
    sed -i '/\[ignored\]/d' "$d/repo"
  fi
  echo "$r" >"$d/rc_repo"
) &

# --- AUR (paru sinon yay) ---
(
  h=""; has paru && h=paru || { has yay && h=yay; }
  if [ -n "$h" ]; then
    LC_ALL=C timeout 40 "$h" -Qua >"$d/aur" 2>"$d/aur.err"; r=$?
    # -Qua renvoie 1 quand il n'y a rien, mais AUSSI hors ligne : seul le
    # message d'erreur fait la différence (un avertissement n'en est pas une) ;
    # 124 = timeout
    [ "$r" = 1 ] && ! grep -qiE 'error|fail|could not|unable' "$d/aur.err" && r=0
    sed -i '/\[ignored\]/d' "$d/aur"   # IgnorePkg : jamais installés, donc pas « en attente »
    echo "$r" >"$d/rc_aur"
  fi
) &

# --- Flatpak ---
(
  if has flatpak; then
    timeout 25 flatpak remote-ls --updates --columns=application,version >"$d/flatpak" 2>/dev/null
    echo $? >"$d/rc_flatpak"
  fi
) &

# --- News Arch ---
(
  timeout 8 curl -fsS https://archlinux.org/feeds/news/ 2>/dev/null \
    | tr '\n' ' ' | sed 's/<item>/\n<item>/g' | sed -n '2,4p' >"$d/news"
) &

# --- infos locales (rapides) ---
{
  echo "helper=$(has paru && echo paru || (has yay && echo yay))"
  echo "checkupdates=$(has checkupdates && echo 1 || echo 0)"
  echo "ratemirrors=$(has cachyos-rate-mirrors && echo 1 || echo 0)"
  echo "flatpak=$(has flatpak && echo 1 || echo 0)"
  echo "pacdiff=$(has pacdiff && echo 1 || echo 0)"
  echo "norepo=$(for r in $(pacman-conf --repo-list 2>/dev/null); do [ -n "$(pacman-conf --repo="$r" Server 2>/dev/null)" ] || printf '%s ' "$r"; done)"
  echo "reboot=$([ -d "/usr/lib/modules/$(uname -r)" ] && echo 0 || echo 1)"
  echo "pacnew=$(if has pacdiff; then pacdiff --output; else find /etc -name '*.pacnew'; fi 2>/dev/null | grep -c '\.pacnew$')"
  echo "orphans=$(pacman -Qdtq 2>/dev/null | wc -l)"
  echo "last=$(grep -a 'starting full system upgrade' /var/log/pacman.log 2>/dev/null | tail -1 | sed 's/^\[\([^]]*\)\].*/\1/')"
} >"$d/info"

wait

# --- taille à télécharger (dépôts) + état du pré-téléchargement ---
# Liste exacte des fichiers que "pacman -Syu" récupérerait (dépendances
# nouvelles comprises), lue dans la base temporaire de checkupdates.
# Ligne : taille<TAB>déjà_en_cache(0/1)<TAB>fichier
pre="${XDG_CACHE_HOME:-$HOME/.cache}/lumishell/pkg"
if has checkupdates && [ "$(cat "$d/rc_repo" 2>/dev/null)" = 0 ] && [ -s "$d/repo" ] && [ -d "$db/sync" ]; then
  pacman -Sup --dbpath "$db" --logfile /dev/null --print-format '%s %f' 2>/dev/null \
    | grep -E '^[0-9]+ .+\.pkg\.tar' | while read -r sz f; do
        c=0
        if [ -e "/var/cache/pacman/pkg/$f" ] || [ -e "$pre/$f" ]; then c=1; fi
        printf '%s\t%s\t%s\n' "$sz" "$c" "$f"
      done >"$d/dl"
fi
# ménage : paquets pré-téléchargés devenus inutiles (déjà installés, ou
# remplacés par une version plus récente)
# (seulement si la liste "dl" est connue : sinon une panne réseau ou une base
# temporaire absente effacerait tout le cache)
if [ -d "$pre" ] && { [ -f "$d/dl" ] || { [ "$(cat "$d/rc_repo" 2>/dev/null)" = 0 ] && [ ! -s "$d/repo" ]; }; }; then
  for f in "$pre"/*.pkg.tar.*; do
    [ -e "$f" ] || continue
    b=${f##*/}; b=${b%.part}; b=${b%.sig}   # .part : téléchargement en pause, à garder
    grep -qF "	$b" "$d/dl" 2>/dev/null || rm -f -- "$f"
  done
  find "$pre" -mindepth 1 -maxdepth 1 -type d -name 'download-*' -mmin +60 -exec rm -rf {} + 2>/dev/null
fi
echo "fakeroot=$(has fakeroot && echo 1 || echo 0)" >>"$d/info"

echo '##info';    cat "$d/info"
for s in repo aur flatpak; do
  [ -f "$d/rc_$s" ] && echo "rc_$s=$(cat "$d/rc_$s")"
done
[ -f "$d/repo_err" ] && echo "repo_err=$(cat "$d/repo_err")"
echo '##repo';    cat "$d/repo" 2>/dev/null
echo '##aur';     cat "$d/aur" 2>/dev/null
echo '##flatpak'; cat "$d/flatpak" 2>/dev/null
echo '##news';    cat "$d/news" 2>/dev/null
echo '##dl';      cat "$d/dl" 2>/dev/null
true
