#!/bin/sh
# Recherche de paquets pour le module Mises à jour (services/PkgSearch.qml).
#   usage : search-packages.sh <pacman|paru|yay|flatpak|brew|rpm-ostree> <recherche…>
# Sortie : une ligne par paquet, séparée par des tabulations :
#   source  nom  version  installé(0/1)  dépôt  description  popularité  périmé(0/1)
#   source = repo | aur | flatpak
# Erreurs : "#err<TAB>source<TAB>message"
#
# pacman / paru / yay : dépôts (pacman -Ss, base locale) ; paru / yay ajoutent
# l'AUR via son API officielle (pas de sortie texte du helper à deviner).
# flatpak : flatpak search sur les dépôts configurés (flathub…).

inst=$1; shift
q=$*
[ -n "$inst" ] && [ -n "$q" ] || { echo "usage : $0 <installeur> <recherche>" >&2; exit 2; }
set -f   # pas d'expansion de * ? [ dans la recherche

search_repo() {
  # pacman attend des regex : « c++ » doit rester le texte « c++ »
  re=$(printf '%s' "$q" | sed 's/[][\.*^$+?(){}|]/\\&/g')
  out=$(LC_ALL=C pacman -Ss -- $re 2>&1); rc=$?
  # 1 = aucun résultat… ou une erreur (regex invalide) : pacman écrit alors "error:"
  case "$out" in error:*\ regular\ expression*) printf '#err\trepo\tRecherche invalide (caractère spécial de regex)\n'; return ;;
                 error:*) printf '#err\trepo\t%s\n' "$(printf '%s' "$out" | head -1)"; return ;; esac
  [ "$rc" -eq 0 ] || return
  printf '%s\n' "$out" | awk '
    /^[^ ]/ { split($1, a, "/"); repo = a[1]; name = a[2]; ver = $2; inst = ($0 ~ /\[installed/) ? 1 : 0; next }
    /^ /    { d = $0; sub(/^ +/, "", d); gsub(/\t/, " ", d)
              printf "repo\t%s\t%s\t%d\t%s\t%s\t0\t0\n", name, ver, inst, repo, d }'
}

search_aur() {
  command -v curl >/dev/null 2>&1 || { printf '#err\taur\tcurl est introuvable\n'; return; }
  command -v jq >/dev/null 2>&1 || { printf '#err\taur\tjq est introuvable (sudo pacman -S jq)\n'; return; }
  # l'API ne prend qu'un mot : on envoie le plus long, les autres filtrent ensuite
  key=$(printf '%s\n' $q | awk '{ if (length($0) > length(k)) k = $0 } END { print k }')
  url="https://aur.archlinux.org/rpc/v5/search/$(printf '%s' "$key" | jq -sRr @uri)?by=name-desc"
  json=$(curl -sf --max-time 10 "$url") || { printf '#err\taur\tAUR injoignable\n'; return; }
  err=$(printf '%s' "$json" | jq -r 'select(.type == "error") | .error' 2>/dev/null)
  if [ -n "$err" ]; then
    case "$err" in
      *[Tt]oo\ many*)  err="AUR : trop de résultats, précise la recherche" ;;
      *too\ small*)    err="AUR : recherche trop courte (2 lettres minimum)" ;;
    esac
    printf '#err\taur\t%s\n' "$err"; return
  fi
  pacman -Qq 2>/dev/null | sort >"$tmp/installed"
  printf '%s' "$json" | jq -r --arg q "$q" '
    ($q | ascii_downcase | split(" ") | map(select(length > 0))) as $ws
    | .results[]
    | select(((.Name + " " + (.Description // "")) | ascii_downcase) as $t | all($ws[]; . as $w | $t | contains($w)))
    | ["aur", .Name, .Version, "0", "aur", ((.Description // "") | gsub("[\t\n]"; " ")),
       (.Popularity | tostring), (if .OutOfDate then "1" else "0" end)] | @tsv' \
  | awk -F '\t' -v OFS='\t' 'FILENAME == ARGV[1] { i[$0] = 1; next } { if ($2 in i) $4 = 1; print }' "$tmp/installed" -
}

search_flatpak() {
  command -v flatpak >/dev/null 2>&1 || { printf '#err\tflatpak\tflatpak est introuvable\n'; return; }
  flatpak list --app --columns=application 2>/dev/null | sort >"$tmp/installed"
  # flatpak ne prend qu'un mot : on envoie le plus long, les autres filtrent ensuite
  key=$(printf '%s\n' $q | awk '{ if (length($0) > length(k)) k = $0 } END { print k }')
  out=$(timeout 20 flatpak search --columns=application,version,remotes,name,description -- "$key" 2>&1) \
    || { printf '#err\tflatpak\t%s\n' "$(printf '%s' "$out" | head -1)"; return; }
  printf '%s\n' "$out" | Q=$q K=$key awk -F '\t' -v OFS='\t' '
    BEGIN { nw = split(tolower(ENVIRON["Q"]), w, " "); key = tolower(ENVIRON["K"]) }
    FILENAME == ARGV[1] { i[$0] = 1; next }   # pas NR == FNR : faux si aucune app installée (fichier vide)
    NF >= 4 { t = tolower($0); for (k = 1; k <= nw; k++) if (w[k] != key && !index(t, w[k])) next
              split($3, r, ","); d = $4 ($5 != "" ? " — " $5 : "")
              print "flatpak", $1, $2, ($1 in i) ? 1 : 0, r[1], d, 0, 0 }' "$tmp/installed" -
}

tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT

case "$inst" in
  pacman)   search_repo ;;
  paru|yay) search_repo; search_aur ;;
  flatpak)  search_flatpak ;;
  brew|rpm-ostree) sh "$(dirname "$0")/pkg-ostree.sh" search "$inst" "$q" ;;   # Bazzite
  *) echo "installeur inconnu : $inst" >&2; exit 2 ;;
esac
exit 0
