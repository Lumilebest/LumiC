#!/bin/sh
# Paquets sur Bazzite (Fedora atomique) : même format de sortie que les
# scripts pacman, qui passent la main ici si /run/ostree-booted existe.
#   check                       mises à jour (format de check-updates.sh)
#   list                        paquets installés (format de list-installed.sh)
#   search <installeur> <mots>  flatpak est géré par search-packages.sh
#   install <brew|cask|rpm-ostree> <paquet>
#   remove  <brew|cask|rpm-ostree> <paquet>
#   update  <all|repo|flatpak|brew>
# Sources : repo = image système et paquets ajoutés par-dessus (« couches »),
# brew = Homebrew, flatpak. Rien ici ne demande root pour lire.

cache="${XDG_CACHE_HOME:-$HOME/.cache}/lumishell"
brew=/home/linuxbrew/.linuxbrew/bin/brew   # absent du PATH de la session graphique
[ -x "$brew" ] || brew=$(command -v brew 2>/dev/null)
export HOMEBREW_NO_ENV_HINTS=1 HOMEBREW_NO_ANALYTICS=1
has() { command -v "$1" >/dev/null 2>&1; }

status() { LC_ALL=C timeout 20 rpm-ostree status --json 2>/dev/null; }
# déploiement qui servira au prochain démarrage : le premier de la liste
NEXT='.deployments[0]'
# paquets demandés, dépôts et fichiers .rpm (« [sha256:]nom-version-release.arch »)
LAYERS="$NEXT | ((.[\"requested-packages\"] // []) + ((.[\"requested-local-packages\"] // [])
  | map(split(\":\") | last | split(\" \") | last | sub(\"-[^-]+-[^-]+\$\"; \"\"))))[]"

check() {
  d=$(mktemp -d) || exit 1
  trap 'rm -rf "$d"' EXIT
  mkdir -p "$cache"
  status >"$d/status"
  j() { jq -r "$1" "$d/status" 2>/dev/null; }

  # --- image système : empreinte en ligne comparée à celle du prochain démarrage ---
  (
    ref=$(j "$NEXT[\"container-image-reference\"] // \"\"" | sed 's#^.*docker://##; s#^.*registry:##')
    have=$(j "$NEXT[\"container-image-reference-digest\"] // \"\"")
    ver=$(j "$NEXT | .version // \"\"")
    [ -s "$d/status" ] || { echo 1 >"$d/rc_image"; exit; }
    case "$ref" in
      ""|/*|*containers-storage:*|*oci:*|*oci-archive:*|*@sha256:*) echo 0 >"$d/rc_image"; exit ;;   # image locale ou figée
    esac
    if out=$(timeout 40 skopeo inspect --no-tags "docker://$ref" 2>"$d/image.err"); then
      new=$(printf '%s' "$out" | jq -r '.Digest // ""')
      nver=$(printf '%s' "$out" | jq -r '.Labels["org.opencontainers.image.version"] // "nouvelle version"')
      name=${ref##*/}; name=${name%%:*}
      [ -n "$new" ] && [ "$new" != "$have" ] && printf '%s %s -> %s\n' "$name" "${ver:-?}" "$(printf '%s' "$nver" | tr ' ' '-')" >"$d/image"
      echo 0 >"$d/rc_image"
    else
      echo 1 >"$d/rc_image"
      grep -qiE 'lookup|dial|timeout|network|connection' "$d/image.err" && echo net >"$d/repo_err"
    fi
  ) &

  # --- paquets ajoutés à l'image : version en ligne contre version installée ---
  # Inutile si un redémarrage est en attente : la base RPM est encore l'ancienne.
  (
    [ "$(j "$NEXT.booted")" = true ] || exit 0
    # shellcheck disable=SC2046 — un nom par mot, voulu
    set -- $(j "$LAYERS")
    [ $# -gt 0 ] && has dnf5 || exit 0
    timeout 90 dnf5 -q repoquery --latest-limit=1 --arch "$(uname -m),noarch" \
      --qf '%{name}\t%{epoch}\t%{version}\t%{release}\n' "$@" >"$d/avail" 2>/dev/null || exit 0
    rpm -q --qf '%{NAME}\t%{EPOCHNUM}\t%{VERSION}\t%{RELEASE}\n' "$@" 2>/dev/null >"$d/have"
    python3 -I - "$d/have" "$d/avail" >"$d/layers" 2>/dev/null <<'PY'
import sys, rpm
def load(path):
    return {f[0]: tuple(f[1:]) for f in (l.rstrip("\n").split("\t") for l in open(path)) if len(f) == 4}
have, avail = load(sys.argv[1]), load(sys.argv[2])
for name in sorted(have.keys() & avail.keys()):
    if rpm.labelCompare(avail[name], have[name]) > 0:
        print(name, "-".join(have[name][1:]), "->", "-".join(avail[name][1:]))
PY
  ) &

  # --- Flatpak ---
  (
    if has flatpak; then
      timeout 25 flatpak remote-ls --updates --columns=application,version >"$d/flatpak" 2>/dev/null
      echo $? >"$d/rc_flatpak"
    fi
  ) &

  # --- Homebrew (rafraîchit d'abord son catalogue, sans rien installer) ---
  (
    [ -n "$brew" ] || exit 0
    timeout 90 "$brew" outdated --json=v2 >"$d/brew.json" 2>/dev/null; r=$?
    jq -r '(.formulae[] | [.name, (.installed_versions | last), .current_version, ""]),
           (.casks[] | [.name, (.installed_versions | if type == "array" then last else . end), .current_version, "cask"])
           | @tsv' "$d/brew.json" >"$d/brew" 2>/dev/null || r=1
    echo "$r" >"$d/rc_brew"
  ) &

  # --- versions de Bazzite, au format des news Arch ---
  (
    pre=false
    j "$NEXT[\"container-image-reference\"] // \"\"" | grep -qE ':(testing|unstable)' && pre=true
    timeout 8 curl -fsS 'https://api.github.com/repos/ublue-os/bazzite/releases?per_page=10' 2>/dev/null \
      | jq -r --argjson pre "$pre" '[.[] | select(.prerelease == $pre)][:3][]
          | "<item><title>" + ((.name // .tag_name) | @html) + "</title><link>" + .html_url
            + "</link><pubDate>" + .published_at + "</pubDate></item>"' >"$d/news" 2>/dev/null
  ) &

  {
    echo "helper="
    echo "checkupdates=1"
    echo "flatpak=$(has flatpak && echo 1 || echo 0)"
    echo "brew=$([ -n "$brew" ] && echo 1 || echo 0)"
    echo "pacdiff=0"
    echo "fakeroot=0"
    echo "pacnew=0"
    echo "orphans=0"
    [ "$(j "$NEXT.booted")" = false ] && echo "reboot=1" || echo "reboot=0"
    echo "pending=$(j "$NEXT | select(.booted == false) | .version // \"\"")"
    # création du déploiement démarré ; à défaut, date de son image
    o=$(j '.deployments[] | select(.booted) | "/ostree/deploy/\(.osname)/deploy/\(.checksum).\(.serial).origin"')
    t=$(stat -c %Y "$o" 2>/dev/null || j '.deployments[] | select(.booted) | .timestamp // empty')
    [ -n "$t" ] && echo "last=$(date -d "@$t" +%FT%T%z)"
  } >"$d/info"
  wait

  echo '##info'; cat "$d/info"
  echo "rc_repo=$(cat "$d/rc_image" 2>/dev/null || echo 1)"
  for s in flatpak brew; do [ -f "$d/rc_$s" ] && echo "rc_$s=$(cat "$d/rc_$s")"; done
  [ -f "$d/repo_err" ] && echo "repo_err=$(cat "$d/repo_err")"
  echo '##repo';    cat "$d/image" "$d/layers" 2>/dev/null
  echo '##aur'
  echo '##flatpak'; cat "$d/flatpak" 2>/dev/null
  echo '##brew';    cat "$d/brew" 2>/dev/null
  echo '##news';    cat "$d/news" 2>/dev/null
  echo '##dl'
  true
}

list() {
  tmp=$(mktemp -d) || exit 1
  trap 'rm -rf "$tmp"' EXIT
  status >"$tmp/status"
  if [ -n "$brew" ]; then
    { "$brew" info --json=v2 --installed >"$tmp/brew.json" 2>/dev/null
      p=$("$brew" --prefix 2>/dev/null)
      du -sk "$p"/Cellar/* "$p"/Caskroom/* 2>/dev/null | sed 's#\t.*/#\t#' >"$tmp/size"; } &
  fi
  # paquets demandés par-dessus l'image, pas les milliers de l'image elle-même
  jq -r "$LAYERS" "$tmp/status" 2>/dev/null | while read -r n; do
    rpm -q --quiet "$n" 2>/dev/null \
      && LC_ALL=C rpm -q --qf 'repo\t%{NAME}\t%{VERSION}-%{RELEASE}\t%{LONGSIZE}\t%{INSTALLTIME}\t1\t0\t\t%{SUMMARY}\n' "$n" 2>/dev/null \
      || printf 'repo\t%s\tau prochain démarrage\t0\t0\t1\t0\t\t\n' "$n"
  done
  wait
  if [ -s "$tmp/brew.json" ]; then
    jq -r --rawfile size "$tmp/size" '
      ($size | split("\n") | map(split("\t") | select(length == 2) | {key: .[1], value: (.[0] | tonumber * 1024)}) | from_entries) as $sz
      | ([.formulae[].installed[-1].runtime_dependencies // [] | map(.full_name | split("/") | last)[]]
         | group_by(.) | map({key: .[0], value: length}) | from_entries) as $req
      | def clean: (. // "") | gsub("[\t\n]"; " ");
        (.formulae[] | .installed[-1] as $i
          | ["brew", .name, $i.version, ($sz[.name] // 0), ($i.time // 0),
             (if $i.installed_on_request then 1 else 0 end), ($req[.name] // 0), "", (.desc | clean)]),
        (.casks[] | ["brew", .token, (.installed // .version), ($sz[.token] // 0), (.installed_time // 0), 1, 0, "cask", (.desc | clean)])
      | @tsv' "$tmp/brew.json"
  fi
}

search() {
  inst=$1; shift
  q=$*
  set -f
  # un seul mot part en recherche, le plus long ; les autres filtrent ensuite
  # shellcheck disable=SC2086
  key=$(printf '%s\n' $q | awk '{ if (length($0) > length(k)) k = $0 } END { print k }')
  case "$inst" in
    brew)
      [ -n "$brew" ] || { printf '#err\tbrew\tHomebrew est introuvable\n'; return; }
      # « / » autour du mot = regex pour brew
      key=$(printf '%s' "$key" | tr -d '/')
      # noms d'abord, puis descriptions ; 40 de chaque au plus : brew lit
      # ensuite la fiche de chacun
      find_brew() {
        { "$brew" search "$1" "$key"; "$brew" search "$1" --desc "$key"; } 2>/dev/null \
          | grep -v '^==>' | sed 's/[: ].*//; /^$/d' | awk '!vu[$0]++' | head -40
      }
      f=$(find_brew --formula)
      c=$(find_brew --cask)
      # shellcheck disable=SC2086
      { [ -n "$f" ] && "$brew" info --json=v2 --formula $f
        [ -n "$c" ] && "$brew" info --json=v2 --cask $c; } 2>/dev/null \
        | jq -r --arg q "$q" '
          ($q | ascii_downcase | split(" ") | map(select(length > 0))) as $ws
          | def clean: (. // "") | gsub("[\t\n]"; " ");
            def keep(n; d): ((n + " " + (d // "")) | ascii_downcase) as $t | all($ws[]; . as $w | $t | contains($w));
          (.formulae[] | select(keep(.full_name; .desc))
            | ["brew", .full_name, .versions.stable, (if (.installed | length) > 0 then 1 else 0 end), "brew", (.desc | clean), 0, (if .deprecated then 1 else 0 end)]),
          # les autres casks ne sont que pour macOS
          (.casks[] | select(.depends_on.macos == null) | select(keep(.token; .desc))
            | ["brew", .token, .version, (if .installed then 1 else 0 end), "cask", (.desc | clean), 0, (if .deprecated then 1 else 0 end)])
          | @tsv' ;;
    rpm-ostree)
      has dnf5 || { printf '#err\trepo\tdnf5 est introuvable\n'; return; }
      key=$(printf '%s' "$key" | tr -d '*?[]{}')   # motifs de dnf5
      out=$(LC_ALL=C timeout 90 dnf5 -q repoquery --latest-limit=1 --arch "$(uname -m),noarch" \
        --qf '%{name}\t%{evr}\t%{repoid}\t%{summary}\n' "*$key*" 2>&1) \
        || { printf '#err\trepo\tDépôts Fedora injoignables ou recherche trop longue\n'; return; }
      { rpm -qa --qf '%{NAME}\n'; status | jq -r "$LAYERS" 2>/dev/null; } | sort -u | sed 's/^/=/' >"${cache:?}/rpm-installed.$$"
      printf '%s\n' "$out" | Q=$q awk -F '\t' -v OFS='\t' '
        BEGIN { n = split(tolower(ENVIRON["Q"]), w, " ") }
        /^=/ { have[substr($0, 2)] = 1; next }
        NF >= 4 { t = tolower($1 " " $4); for (k = 1; k <= n; k++) if (!index(t, w[k])) next
                  print "repo", $1, $2, ($1 in have) ? 1 : 0, $3, $4, 0, 0 }' "$cache/rpm-installed.$$" -
      rm -f "$cache/rpm-installed.$$" ;;
    *) echo "installeur inconnu : $inst" >&2; exit 2 ;;
  esac
}

run() { echo "\$ $*"; echo; "$@"; }

install() {
  [ -n "$2" ] || { echo "paquet manquant" >&2; exit 2; }
  case "$1" in
    brew) run "$brew" install --formula "$2" ;;
    cask) run "$brew" install --cask "$2" ;;
    rpm-ostree)
      echo "⚠ $2 sera ajouté à l'image du système : à garder pour ce qui n'existe"
      echo "  ni en Flatpak ni dans Homebrew. Chaque couche ralentit les mises à jour"
      echo "  et peut les bloquer si elle devient incompatible."
      echo "  Le paquet ne sera utilisable qu'après un redémarrage."
      printf 'Continuer ? [o/N] '; read -r a
      case "$a" in o|O|y|Y|oui|OUI|yes) ;; *) echo "Annulé."; exit 1 ;; esac
      run rpm-ostree install --idempotent "$2" ;;
    *) echo "installeur inconnu : $1" >&2; exit 2 ;;
  esac
}

remove() {
  [ -n "$2" ] || { echo "paquet manquant" >&2; exit 2; }
  case "$1" in
    brew) run "$brew" uninstall --formula "$2" ;;
    cask) run "$brew" uninstall --cask "$2" ;;
    rpm-ostree) run rpm-ostree uninstall "$2" && echo "Effectif au prochain démarrage." ;;
    *) echo "installeur inconnu : $1" >&2; exit 2 ;;
  esac
}

update() {
  case "$1" in
    repo) run rpm-ostree upgrade ;;
    flatpak) run flatpak update ;;
    brew) run "$brew" upgrade ;;
    all)
      # Le service de Bazzite : image, couches, Flatpak et Homebrew. Lancé sans
      # « ujust update », dont le tuyau vers jq masque le code d'erreur.
      if [ -x /usr/libexec/uupd-update ]; then
        bash -c 'set -o pipefail; /usr/libexec/uupd-update | jq --unbuffered -r -R "fromjson? | [(.title, .output, .description) | select(.)] | join(\" \") | select(. != \"\")"'
      else   # autre Fedora atomique
        rc=0
        run rpm-ostree upgrade || rc=$?
        if has flatpak; then run flatpak update || rc=$?; fi
        if [ -n "$brew" ]; then run "$brew" upgrade || rc=$?; fi
        return "$rc"
      fi ;;
    *) echo "source inconnue : $1" >&2; exit 2 ;;
  esac
}

cmd=$1
[ $# -gt 0 ] && shift
mkdir -p "$cache" 2>/dev/null
case "$cmd" in
  check|list|search|install|remove|update) "$cmd" "$@" ;;
  *) echo "usage : $0 check|list|search|install|remove|update" >&2; exit 2 ;;
esac
