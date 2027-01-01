#!/bin/sh
# Applique la palette LumiShell (statique ou extraite du fond d'écran)
# à tout le système : applications GTK3 (Firefox, Thunderbird...),
# GTK4 / libadwaita (Nautilus, apps GNOME), Qt5 / Qt6 (via qt5ct /
# qt6ct), applications KDE (Dolphin, Ark...), Kitty, bordures
# Hyprland, btop, Yapfast (Discord), Aurora (Steam) et VS Code.
#
# Usage : apply-system-theme.sh [--force] <theme.json>
#   theme.json : fichier au format de config/theme.json ou de
#                ~/.config/lumishell/dynamic-theme.json
#   --force    : réapplique même si la palette n'a pas changé
#
# Appelé automatiquement par Theme.qml à chaque changement de thème
# (nouveau fond d'écran, bascule statique/dynamique, démarrage).
#
# Ce qui est écrit (rien dans le dépôt, tout est régénéré) :
#   ~/.local/share/themes/LumiShell{,-alt}/gtk-3.0/gtk.css
#       thème GTK3 = adw-gtk3-dark + couleurs LumiShell. Deux noms
#       alternés : changer de nom de thème force GTK3 (et Firefox) à
#       recharger le CSS EN DIRECT, sans redémarrer les applis.
#   ~/.config/gtk-4.0/lumishell-colors.css (+ @import dans gtk.css)
#   ~/.config/qt5ct/colors/LumiShell.conf, ~/.config/qt6ct/colors/LumiShell.conf
#       (+ clés [Appearance] de qt5ct.conf / qt6ct.conf)
#   ~/.config/kdeglobals : groupes [Colors:*], [UiSettings], [WM]
#   ~/.local/share/color-schemes/LumiShell.colors (schéma KDE complet)
#   ~/.config/kitty/lumishell-colors.conf (+ include dans kitty.conf)
#   ~/.config/lumishell/hyprland-colors.lua (bordures, chargé par hyprland.lua)
#   ~/.config/btop/themes/lumishell.theme (+ color_theme dans btop.conf)
#   ~/.config/cava/themes/lumishell (+ theme dans cava/config)
#   paquet Yapfast io.lumishell.wallpaper (yapfast theme install) et
#   ~/.local/share/applications/io.github.yapfast.Yapfast.desktop
#   (lance Yapfast avec --theme-dev : couleurs rechargées en direct)
#   ~/.config/steaminrust/themes/lumishell/theme.toml (Aurora)
#   settings.json de VS Code : clés workbench.colorCustomizations
#   user.js des profils Firefox : bloc LUMISHELL uniquement
#
# En direct : GTK3/Firefox, Qt, Kitty (SIGUSR1), Hyprland (hyprctl eval),
# btop (SIGUSR2), Yapfast (--theme-dev) et VS Code (relisent leurs fichiers).
# Au prochain lancement : GTK4/libadwaita, applis KDE.
#
# Les fichiers existants (gtk.css, qt6ct.conf, kdeglobals) ne sont
# jamais écrasés : seules les clés concernées sont modifiées.
#
# Dépendances : adw-gtk-theme (GTK3), qt5ct / qt6ct (Qt), glib2
# (gsettings). Chaque partie est ignorée proprement si sa dépendance
# manque.

set -eu

FORCE=0
if [ "${1:-}" = "--force" ]; then FORCE=1; shift; fi

json="${1:-}"
[ -n "$json" ] && [ -f "$json" ] || { echo "usage: apply-system-theme.sh [--force] <theme.json>" >&2; exit 1; }

CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}"
DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/lumishell"
THEMES="$DATA/themes"
NAME="LumiShell"

mkdir -p "$CACHE"

# Un seul passage à la fois (deux changements de fond rapprochés)
exec 9>"$CACHE/system-theme.lock"
flock -w 10 9 || { echo "verrou occupé, abandon" >&2; exit 75; }   # 75 : à réessayer

# Une partie a échoué : la palette n'est pas marquée comme appliquée, le
# prochain passage recommence (fichier témoin : certaines parties tournent
# dans un sous-shell).
FAILED="$CACHE/system-theme.failed"
rm -f "$FAILED"
ko() { : > "$FAILED"; [ $# -eq 0 ] || echo "$1" >&2; }

# ------------------------------------------------------------
# Lecture de la palette
# ------------------------------------------------------------

get() {
    sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\(#[0-9a-fA-F]\{6\}\)\".*/\1/p" "$json" \
        | head -n 1 | tr 'A-F' 'a-f'
}

bg=$(get bg);           bgAlt=$(get bgAlt)
surface=$(get surface); surfaceHi=$(get surfaceHi)
accent=$(get accent);   accent2=$(get accent2); accent3=$(get accent3)
text=$(get text);       textDim=$(get textDim)
danger=$(get danger);   success=$(get success); warning=$(get warning)
[ -n "$surfaceHi" ] || surfaceHi="$surface"
[ -n "$accent3" ] || accent3="$accent2"

for v in "$bg" "$bgAlt" "$surface" "$accent" "$accent2" "$text" "$textDim" "$danger" "$success" "$warning"; do
    [ -n "$v" ] || { echo "palette incomplète dans $json" >&2; exit 1; }
done

# Rien à faire si la palette est identique à la dernière appliquée
sum=$(printf '%s ' "$bg" "$bgAlt" "$surface" "$surfaceHi" "$accent" "$accent2" "$accent3" "$text" "$textDim" \
      "$danger" "$success" "$warning" "v12" \
      "$(ls /usr/share/themes/adw-gtk3-dark/gtk-3.0/gtk.css 2>/dev/null || true)" \
      "$(ls "$CONFIG/btop/btop.conf" 2>/dev/null || true)" \
      "$(ls -d "$CONFIG/Code - OSS/User" "$CONFIG/Code/User" "$CONFIG/VSCodium/User" 2>/dev/null | tr '\n' ' ' || true)" \
      "$(command -v qt5ct qt6ct gsettings kitty btop cava yapfast aurora flatpak spicetify obsidian 2>/dev/null | tr '\n' ' ' || true)" | cksum | cut -d' ' -f1)
if [ "$FORCE" -eq 0 ] && [ -f "$CACHE/system-theme.sum" ] \
   && [ "$(cat "$CACHE/system-theme.sum")" = "$sum" ]; then
    exit 0
fi

# ------------------------------------------------------------
# Outils couleur
# ------------------------------------------------------------

# mix A B t : mélange A et B (t = part de B, 0..1) -> #rrggbb
mix() {
    LC_ALL=C awk -v a="$1" -v b="$2" -v t="$3" '
    function h(s) { return index("0123456789abcdef", s) - 1 }
    function c(s, i) { return h(substr(s, i, 1)) * 16 + h(substr(s, i + 1, 1)) }
    BEGIN {
        printf "#%02x%02x%02x\n",
            int(c(a,2) + (c(b,2) - c(a,2)) * t + 0.5),
            int(c(a,4) + (c(b,4) - c(a,4)) * t + 0.5),
            int(c(a,6) + (c(b,6) - c(a,6)) * t + 0.5)
    }'
}

# rgba #rrggbb alpha -> "rgba(r, g, b, alpha)" (CSS GTK)
rgba() {
    LC_ALL=C awk -v a="$1" -v al="$2" '
    function h(s) { return index("0123456789abcdef", s) - 1 }
    function c(s, i) { return h(substr(s, i, 1)) * 16 + h(substr(s, i + 1, 1)) }
    BEGIN { printf "rgba(%d, %d, %d, %s)\n", c(a,2), c(a,4), c(a,6), al }'
}

# kde #rrggbb -> "r,g,b" (format kdeglobals)
kde() {
    LC_ALL=C awk -v a="$1" '
    function h(s) { return index("0123456789abcdef", s) - 1 }
    function c(s, i) { return h(substr(s, i, 1)) * 16 + h(substr(s, i + 1, 1)) }
    BEGIN { printf "%d,%d,%d\n", c(a,2), c(a,4), c(a,6) }'
}

# qt #rrggbb -> #ffrrggbb (format qt5ct/qt6ct, ARGB)
qt() { printf '#ff%s' "${1#\#}"; }

# Écrit stdin dans $1 de façon atomique (lien symbolique : c'est sa cible qui
# est remplacée ; droits du fichier gardés)
write_file() {
    dest=$(realpath -m -- "$1")
    tmp="$dest.lumishell.tmp"
    mkdir -p "$(dirname "$dest")"
    cat > "$tmp" || { rm -f "$tmp"; return 1; }
    [ ! -f "$dest" ] || chmod --reference="$dest" "$tmp"
    mv -f "$tmp" "$dest"
}

# replace_with FICHIER commande… : remplace FICHIER par la sortie de la
# commande, seulement si elle a réussi et écrit quelque chose. Dans un tube,
# l'échec du premier maillon passerait inaperçu et viderait le fichier.
replace_with() {
    into="$1"; shift
    if "$@" > "$CACHE/out.tmp" && [ -s "$CACHE/out.tmp" ]; then
        write_file "$into" < "$CACHE/out.tmp" || ko "écriture impossible : $into"
    else
        ko "$into laissé tel quel : préparation impossible"
    fi
    rm -f "$CACHE/out.tmp"
}

# ini_merge FICHIER : applique les lignes "mode<TAB>section<TAB>clé<TAB>valeur"
# lues sur stdin. mode "set" = remplace, "default" = seulement si absente.
# Le reste du fichier (autres clés, commentaires) est conservé.
ini_merge() {
    target="$1"
    patch="$CACHE/ini.patch"
    cat > "$patch"
    src="$target"; [ -f "$src" ] || src=/dev/null
    replace_with "$target" env LC_ALL=C awk -F'\t' -v OFS='' '
    NR == FNR {                                  # 1er fichier : le patch
        id = $2 SUBSEP $3                        # même clé 2 fois : la dernière gagne
        if (!(id in idx)) { n++; idx[id] = n; S[n] = $2; K[n] = $3 }
        M[idx[id]] = $1; V[idx[id]] = $4; want[$2] = 1
        next
    }
    # écrit les clés du patch encore absentes de la section sec
    function flush(sec,   i) {
        for (i = 1; i <= n; i++)
            if (S[i] == sec && !done[i]) { print K[i], "=", V[i]; done[i] = 1 }
    }
    # lignes vides gardées en attente : les clés ajoutées passent avant
    function blanks() { while (pend > 0) { print ""; pend-- } }
    /^[[:space:]]*$/ { pend++; out++; next }
    /^[[:space:]]*\[.*\][[:space:]]*$/ {         # en-tête de section
        flush(cur); blanks()
        cur = $0; sub(/^[[:space:]]*\[/, "", cur); sub(/\][[:space:]]*$/, "", cur)
        seen[cur] = 1; out++; print $0; next
    }
    { blanks() }
    (cur in want) && /=/ {
        key = $0; sub(/[[:space:]]*=.*/, "", key); sub(/^[[:space:]]*/, "", key)
        for (i = 1; i <= n; i++) if (S[i] == cur && K[i] == key && !done[i]) {
            done[i] = 1
            if (M[i] == "set") { out++; print K[i], "=", V[i]; next }
        }
    }
    { out++; print $0 }
    END {
        flush(cur); blanks()
        for (i = 1; i <= n; i++) if (!(S[i] in seen)) {
            if (out) print ""
            print "[", S[i], "]"; seen[S[i]] = 1; out++
            flush(S[i])
        }
    }' "$patch" "$src"
    rm -f "$patch"
}

# ------------------------------------------------------------
# Couleurs dérivées
# ------------------------------------------------------------

border=$(mix "$surface" "$text" 0.12)
view_alt=$(mix "$bg" "$bgAlt" 0.5)
disabled_text=$(mix "$textDim" "$bgAlt" 0.45)
light=$(mix "$surfaceHi" "$text" 0.15)
dark=$(mix "$bg" "#000000" 0.35)
mid=$(mix "$surface" "$bg" 0.5)
hover_bg=$(mix "$surface" "$surfaceHi" 0.5)

# ------------------------------------------------------------
# GTK : couleurs nommées libadwaita / adw-gtk3
# ------------------------------------------------------------

gtk_colors() {
    cat <<EOF
/* Généré par LumiShell (apply-system-theme.sh) : ne pas modifier,
   ce fichier est réécrit à chaque changement de fond d'écran. */
@define-color accent_color $accent;
@define-color accent_bg_color $accent;
@define-color accent_fg_color $bg;
@define-color destructive_color $danger;
@define-color destructive_bg_color $danger;
@define-color destructive_fg_color $bg;
@define-color success_color $success;
@define-color success_bg_color $success;
@define-color success_fg_color $bg;
@define-color warning_color $warning;
@define-color warning_bg_color $warning;
@define-color warning_fg_color $bg;
@define-color error_color $danger;
@define-color error_bg_color $danger;
@define-color error_fg_color $bg;
@define-color window_bg_color $bgAlt;
@define-color window_fg_color $text;
@define-color view_bg_color $bg;
@define-color view_fg_color $text;
@define-color headerbar_bg_color $bg;
@define-color headerbar_fg_color $text;
@define-color headerbar_border_color $border;
@define-color headerbar_backdrop_color $bg;
@define-color headerbar_shade_color $(rgba "#000000" 0.36);
@define-color headerbar_darker_shade_color $(rgba "#000000" 0.90);
@define-color sidebar_bg_color $bg;
@define-color sidebar_fg_color $text;
@define-color sidebar_backdrop_color $bg;
@define-color sidebar_border_color $(rgba "#000000" 0.36);
@define-color sidebar_shade_color $(rgba "#000000" 0.25);
@define-color secondary_sidebar_bg_color $bgAlt;
@define-color secondary_sidebar_fg_color $text;
@define-color secondary_sidebar_backdrop_color $bgAlt;
@define-color card_bg_color $surface;
@define-color card_fg_color $text;
@define-color card_shade_color $(rgba "#000000" 0.36);
@define-color thumbnail_bg_color $surface;
@define-color thumbnail_fg_color $text;
@define-color dialog_bg_color $bgAlt;
@define-color dialog_fg_color $text;
@define-color popover_bg_color $bgAlt;
@define-color popover_fg_color $text;
@define-color popover_shade_color $(rgba "#000000" 0.25);
@define-color shade_color $(rgba "#000000" 0.36);
@define-color scrollbar_outline_color $(rgba "#000000" 0.50);
EOF
}

# GTK3 : thème complet (adw-gtk3-dark + nos couleurs), deux noms alternés
ADW3=/usr/share/themes/adw-gtk3-dark/gtk-3.0/gtk.css
gtk3_name=""
if [ -f "$ADW3" ]; then
    current=""
    if command -v gsettings >/dev/null 2>&1; then
        current=$(gsettings get org.gnome.desktop.interface gtk-theme 2>/dev/null | tr -d "'" || true)
    fi
    if [ "$current" = "$NAME" ]; then gtk3_name="$NAME-alt"; else gtk3_name="$NAME"; fi

    for t in "$NAME" "$NAME-alt"; do
        # on (ré)écrit le thème cible ; l'autre n'est créé que s'il manque
        [ "$t" = "$gtk3_name" ] || [ ! -f "$THEMES/$t/gtk-3.0/gtk.css" ] || continue
        write_file "$THEMES/$t/index.theme" <<EOF
[Desktop Entry]
Type=X-GNOME-Metatheme
Name=$t
Comment=adw-gtk3-dark aux couleurs du fond d'écran (LumiShell)

[X-GNOME-Metatheme]
GtkTheme=$t
EOF
        { printf '@import url("file://%s");\n\n' "$ADW3"; gtk_colors; } \
            | write_file "$THEMES/$t/gtk-3.0/gtk.css"
    done
else
    echo "adw-gtk-theme absent : thème GTK3 ignoré (sudo pacman -S adw-gtk-theme)" >&2
fi

# GTK4 / libadwaita : fichier de couleurs importé par ~/.config/gtk-4.0/gtk.css
gtk_colors | write_file "$CONFIG/gtk-4.0/lumishell-colors.css"
GTK4_CSS="$CONFIG/gtk-4.0/gtk.css"
if ! grep -qs "lumishell-colors.css" "$GTK4_CSS"; then
    gtk4_css() { echo "@import 'lumishell-colors.css';" && if [ -f "$GTK4_CSS" ]; then cat "$GTK4_CSS"; fi; }
    replace_with "$GTK4_CSS" gtk4_css
fi

# Application : thème sombre partout + nouveau thème GTK3 (rechargé en direct)
if command -v gsettings >/dev/null 2>&1; then
    gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark' 2>/dev/null || true
    [ -z "$gtk3_name" ] || gsettings set org.gnome.desktop.interface gtk-theme "$gtk3_name" 2>/dev/null || true
fi

# ------------------------------------------------------------
# Qt5 / Qt6 (qt5ct / qt6ct)
# ------------------------------------------------------------
# Ordre des rôles QPalette : WindowText, Button, Light, Midlight, Dark,
# Mid, Text, BrightText, ButtonText, Base, Window, Shadow, Highlight,
# HighlightedText, Link, LinkVisited, AlternateBase, NoRole,
# ToolTipBase, ToolTipText, PlaceholderText (21 rôles, comme les
# schémas fournis par qt5ct/qt6ct ; Qt 6 dérive Accent de Highlight)

qt_roles() {  # $1 = texte, $2 = surbrillance
    printf '%s, ' \
        "$(qt "$1")" "$(qt "$surface")" "$(qt "$light")" "$(qt "$surfaceHi")" "$(qt "$dark")" \
        "$(qt "$mid")" "$(qt "$1")" "$(qt "#ffffff")" "$(qt "$1")" "$(qt "$bg")" \
        "$(qt "$bgAlt")" "$(qt "#000000")" "$(qt "$2")" "$(qt "$bg")" "$(qt "$accent")" \
        "$(qt "$accent2")" "$(qt "$view_alt")" "$(qt "$bg")" "$(qt "$surface")" "$(qt "$text")" \
        "$(qt "$textDim")" \
        | sed 's/, $//'
}

qt_scheme() {
    cat <<EOF
[ColorScheme]
active_colors=$(qt_roles "$text" "$accent")
inactive_colors=$(qt_roles "$text" "$(mix "$accent" "$bgAlt" 0.25)")
disabled_colors=$(qt_roles "$disabled_text" "$surfaceHi")
EOF
}

for ct in qt5ct qt6ct; do
    command -v "$ct" >/dev/null 2>&1 || continue
    qt_scheme | write_file "$CONFIG/$ct/colors/$NAME.conf"
    printf 'set\tAppearance\tcolor_scheme_path\t%s\nset\tAppearance\tcustom_palette\ttrue\ndefault\tAppearance\tstyle\tFusion\ndefault\tAppearance\tstandard_dialogs\tdefault\n' \
        "$CONFIG/$ct/colors/$NAME.conf" | ini_merge "$CONFIG/$ct/$ct.conf"
done

# ------------------------------------------------------------
# Applications KDE (Dolphin, Ark, Kate...) : kdeglobals
# ------------------------------------------------------------
# Ces applis lisent leurs couleurs de vue / sélection dans kdeglobals
# (KColorScheme), en plus de la palette Qt.

kde_group() {  # section fond fond_alt
    s="Colors:$1"
    printf 'set\t%s\tBackgroundNormal\t%s\n'    "$s" "$(kde "$2")"
    printf 'set\t%s\tBackgroundAlternate\t%s\n' "$s" "$(kde "$3")"
    printf 'set\t%s\tForegroundNormal\t%s\n'    "$s" "$(kde "$text")"
    printf 'set\t%s\tForegroundInactive\t%s\n'  "$s" "$(kde "$textDim")"
    printf 'set\t%s\tForegroundActive\t%s\n'    "$s" "$(kde "$accent")"
    printf 'set\t%s\tForegroundLink\t%s\n'      "$s" "$(kde "$accent")"
    printf 'set\t%s\tForegroundVisited\t%s\n'   "$s" "$(kde "$accent2")"
    printf 'set\t%s\tForegroundNegative\t%s\n'  "$s" "$(kde "$danger")"
    printf 'set\t%s\tForegroundNeutral\t%s\n'   "$s" "$(kde "$warning")"
    printf 'set\t%s\tForegroundPositive\t%s\n'  "$s" "$(kde "$success")"
    printf 'set\t%s\tDecorationFocus\t%s\n'     "$s" "$(kde "$accent")"
    printf 'set\t%s\tDecorationHover\t%s\n'     "$s" "$(kde "$accent")"
}

KDE_PATCH="$CACHE/kde-colors.patch"
{
    kde_group Window        "$bgAlt"   "$bg"
    kde_group View          "$bg"      "$view_alt"
    kde_group Button        "$surface" "$hover_bg"
    kde_group Tooltip       "$surface" "$bgAlt"
    kde_group Header        "$bg"      "$bgAlt"
    kde_group Complementary "$bg"      "$bgAlt"
    kde_group Selection     "$accent"  "$(mix "$accent" "$bg" 0.25)"
    # texte lisible sur la sélection (accent clair -> texte sombre)
    printf 'set\tColors:Selection\tForegroundNormal\t%s\n' "$(kde "$bg")"
    printf 'set\tColors:Selection\tForegroundActive\t%s\n' "$(kde "$bg")"
    printf 'set\tColors:Selection\tForegroundInactive\t%s\n' "$(kde "$(mix "$bg" "$accent" 0.35)")"
    printf 'set\tGeneral\tColorScheme\t%s\n' "$NAME"
    # barres de titre KDE (si une appli dessine les siennes)
    printf 'set\tWM\tactiveBackground\t%s\n'   "$(kde "$bg")"
    printf 'set\tWM\tactiveForeground\t%s\n'   "$(kde "$text")"
    printf 'set\tWM\tactiveBlend\t%s\n'        "$(kde "$text")"
    printf 'set\tWM\tinactiveBackground\t%s\n' "$(kde "$bg")"
    printf 'set\tWM\tinactiveForeground\t%s\n' "$(kde "$textDim")"
    printf 'set\tWM\tinactiveBlend\t%s\n'      "$(kde "$textDim")"
    # effets standard de Breeze Dark (éléments désactivés / inactifs)
    printf 'set\tColorEffects:Disabled\t%s\t%s\n' \
        Color 56,56,56 ColorAmount 0 ColorEffect 0 ContrastAmount 0.65 \
        ContrastEffect 1 IntensityAmount 0.1 IntensityEffect 2
    printf 'set\tColorEffects:Inactive\t%s\t%s\n' \
        ChangeSelectionColor true Color 112,111,110 ColorAmount 0.025 ColorEffect 2 \
        ContrastAmount 0.1 ContrastEffect 2 Enable false IntensityAmount 0 IntensityEffect 0
} > "$KDE_PATCH"

# Schéma de couleurs KDE complet : sans ce fichier, les applis KDE
# (KColorSchemeManager) ne trouvent pas "LumiShell", repassent sur
# Breeze clair et mélangent fond clair + texte clair (illisible).
SCHEME="$DATA/color-schemes/$NAME.colors"
rm -f "$SCHEME"
{
    cat "$KDE_PATCH"
    printf 'set\tGeneral\tName\t%s\n' "$NAME"
    printf 'set\tKDE\tcontrast\t4\n'
} | ini_merge "$SCHEME"

# [UiSettings] ColorScheme : clé lue par les applis KDE 6 (Dolphin...).
# Absente, elles choisissent Breeze d'office et ignorent nos couleurs.
{
    cat "$KDE_PATCH"
    printf 'set\tUiSettings\tColorScheme\t%s\n' "$NAME"
} | ini_merge "$CONFIG/kdeglobals"
rm -f "$KDE_PATCH"

# ------------------------------------------------------------
# Applications : terminal, Hyprland, btop, Yapfast, VS Code, Firefox
# ------------------------------------------------------------

# replace_block FICHIER DÉBUT FIN : remplace (ou ajoute à la fin) le
# bloc délimité par les lignes DÉBUT et FIN par le contenu de stdin.
# Tout ce qui est hors du bloc (réglages perso) est conservé.
replace_block() {
    block="$CACHE/block.tmp"
    cat > "$block"
    src="$1"; [ -f "$src" ] || src=/dev/null
    if grep -qxF -- "$2" "$src" && ! grep -qxF -- "$3" "$src"; then
        rm -f "$block"
        ko "$1 laissé tel quel : ligne « $3 » manquante"
        return 0
    fi
    replace_with "$1" env LC_ALL=C awk -v b="$2" -v e="$3" -v f="$block" '
    function emit(  l) { print b; while ((getline l < f) > 0) print l; close(f); print e; done = 1 }
    $0 == b { skip = 1; next }
    $0 == e { skip = 0; if (!done) emit(); next }
    !skip { print }
    END { if (!done) emit() }' "$src"
    rm -f "$block"
}

# Palette ANSI 16 couleurs : rouge / vert / jaune gardent leur sens,
# bleu / magenta / cyan prennent les accents du fond d'écran.
c0=$surface;  c8=$(mix "$surfaceHi" "$text" 0.30)
c1=$danger;   c9=$(mix "$danger" "#ffffff" 0.20)
c2=$success;  c10=$(mix "$success" "#ffffff" 0.20)
c3=$warning;  c11=$(mix "$warning" "#ffffff" 0.20)
c4=$accent;   c12=$(mix "$accent" "#ffffff" 0.20)
c5=$accent2;  c13=$(mix "$accent2" "#ffffff" 0.20)
c6=$accent3;  c14=$(mix "$accent3" "#ffffff" 0.20)
c7=$textDim;  c15=$text

# --- Kitty : fichier inclus par kitty.conf, rechargé en direct (SIGUSR1)
if command -v kitty >/dev/null 2>&1; then
    write_file "$CONFIG/kitty/lumishell-colors.conf" <<EOF
# Généré par LumiShell (apply-system-theme.sh) : réécrit à chaque fond d'écran.
foreground              $text
background              $bg
selection_foreground    $bg
selection_background    $accent
cursor                  $accent
cursor_text_color       $bg
url_color               $accent2
active_border_color     $accent
inactive_border_color   $surfaceHi
bell_border_color       $warning
active_tab_foreground   $bg
active_tab_background   $accent
inactive_tab_foreground $textDim
inactive_tab_background $bgAlt
tab_bar_background      $bg
mark1_foreground        $bg
mark1_background        $accent
color0  $c0
color1  $c1
color2  $c2
color3  $c3
color4  $c4
color5  $c5
color6  $c6
color7  $c7
color8  $c8
color9  $c9
color10 $c10
color11 $c11
color12 $c12
color13 $c13
color14 $c14
color15 $c15
EOF
    KITTY_CONF="$CONFIG/kitty/kitty.conf"
    if ! grep -qs '^include lumishell-colors.conf' "$KITTY_CONF"; then
        kitty_conf() {
            if [ -s "$KITTY_CONF" ]; then cat "$KITTY_CONF" && echo || return 1; fi
            printf '# Couleurs du fond d'"'"'écran (LumiShell)\ninclude lumishell-colors.conf\n'
        }
        replace_with "$KITTY_CONF" kitty_conf
    fi
    pkill -USR1 -x kitty 2>/dev/null || true
fi

# --- Hyprland : bordures. Fichier Lua chargé par hyprland.lua (dofile)
# au démarrage / rechargement, et appliqué tout de suite via hyprctl eval.
hx() { printf '%s' "${1#\#}"; }
HYPR_LUA="$CONFIG/lumishell/hyprland-colors.lua"
write_file "$HYPR_LUA" <<EOF
-- Généré par LumiShell (apply-system-theme.sh) : réécrit à chaque fond d'écran.
hl.config({
    general = {
        col = {
            active_border   = { colors = {"rgba($(hx "$accent")ee)", "rgba($(hx "$accent2")ee)"}, angle = 45 },
            inactive_border = "rgba($(hx "$surfaceHi")aa)",
        },
    },
})
EOF
if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ] && command -v hyprctl >/dev/null 2>&1; then
    hyprctl eval "dofile(\"$HYPR_LUA\")" >/dev/null 2>&1 || true
fi

# --- CAVA : dégradé du bas vers le haut, comme dans le panneau Son.
if command -v cava >/dev/null 2>&1; then
    write_file "$CONFIG/cava/themes/lumishell" <<EOF
[color]
gradient = 1
gradient_color_1 = '$accent3'
gradient_color_2 = '$accent'
gradient_color_3 = '$accent2'
EOF
    ini_merge "$CONFIG/cava/config" <<EOF
set	color	theme	'lumishell'
EOF
fi

# --- btop : thème dédié, sélectionné dans btop.conf, rechargé (SIGUSR2)
if command -v btop >/dev/null 2>&1; then
    write_file "$CONFIG/btop/themes/lumishell.theme" <<EOF
# Généré par LumiShell (apply-system-theme.sh)
theme[main_bg]="$bg"
theme[main_fg]="$text"
theme[title]="$text"
theme[hi_fg]="$accent"
theme[selected_bg]="$surfaceHi"
theme[selected_fg]="$text"
theme[inactive_fg]="$c8"
theme[graph_text]="$textDim"
theme[meter_bg]="$surface"
theme[proc_misc]="$accent2"
theme[cpu_box]="$accent"
theme[mem_box]="$accent2"
theme[net_box]="$accent3"
theme[proc_box]="$accent"
theme[div_line]="$surfaceHi"
theme[temp_start]="$success"
theme[temp_mid]="$warning"
theme[temp_end]="$danger"
theme[cpu_start]="$accent3"
theme[cpu_mid]="$accent"
theme[cpu_end]="$accent2"
theme[free_start]="$success"
theme[free_mid]="$c10"
theme[free_end]="$success"
theme[cached_start]="$accent3"
theme[cached_mid]="$c14"
theme[cached_end]="$accent3"
theme[available_start]="$accent"
theme[available_mid]="$c12"
theme[available_end]="$accent"
theme[used_start]="$accent2"
theme[used_mid]="$c13"
theme[used_end]="$danger"
theme[download_start]="$accent3"
theme[download_mid]="$accent"
theme[download_end]="$c12"
theme[upload_start]="$accent2"
theme[upload_mid]="$accent"
theme[upload_end]="$c13"
theme[process_start]="$accent3"
theme[process_mid]="$accent"
theme[process_end]="$accent2"
EOF
    BTOP_CONF="$CONFIG/btop/btop.conf"
    # choisi une seule fois (marqueur) : un autre thème choisi ensuite est respecté
    if [ -f "$BTOP_CONF" ] && [ ! -f "$CACHE/btop-chosen" ]; then
        grep -q '^color_theme = "lumishell"' "$BTOP_CONF" \
            || replace_with "$BTOP_CONF" sed 's/^color_theme = .*/color_theme = "lumishell"/' "$BTOP_CONF"
        ! grep -q '^color_theme = "lumishell"' "$BTOP_CONF" || touch "$CACHE/btop-chosen"
    fi
    pkill -USR2 -x btop 2>/dev/null || true
fi

# --- Client Discord natif : Yapfast (Rust, pas de CSS).
# Les couleurs de texte sont corrigées pour garder un contraste >= 4.5:1
# (Yapfast refuse un thème illisible). Paquet installé par
# « yapfast theme install » ; choisi dans layout.json au premier passage
# si Yapfast est fermé.
YAPFAST_DIR="$DATA/yapfast"
if command -v python3 >/dev/null 2>&1 && command -v yapfast >/dev/null 2>&1; then
    yap_running=0
    pgrep -x yapfast >/dev/null 2>&1 && yap_running=1
    python3 -I - "$YAPFAST_DIR" "$CACHE/yapfast-theme" \
        "$(command -v yapfast)" "$yap_running" \
        "$bg" "$bgAlt" "$surface" "$surfaceHi" "$accent" "$accent2" "$accent3" \
        "$text" "$textDim" "$success" "$warning" "$danger" <<'PY' || ko
import json, os, shutil, subprocess, sys

(yap_dir, yap_src, has_yap, yap_running,
 bg, bgAlt, surface, surfaceHi, accent, accent2, accent3,
 text, textDim, success, warning, danger) = sys.argv[1:]

def rgb(h): return [int(h[i:i + 2], 16) for i in (1, 3, 5)]
def hx(c): return "#%02x%02x%02x" % tuple(max(0, min(255, round(v))) for v in c)
def mix(a, b, t): return hx([x + (y - x) * t for x, y in zip(rgb(a), rgb(b))])
def lum(h):
    def ch(v):
        v /= 255
        return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4
    r, g, b = (ch(v) for v in rgb(h))
    return 0.2126 * r + 0.7152 * g + 0.0722 * b
def contrast(a, b):
    la, lb = sorted((lum(a), lum(b)), reverse=True)
    return (la + 0.05) / (lb + 0.05)
dark = lum(bg) < 0.5
pole = "#ffffff" if dark else "#000000"
def readable(fg, grounds, need=4.7):
    # éclaircit (thème sombre) ou fonce fg jusqu'au contraste voulu
    for i in range(21):
        c = mix(fg, pole, i / 20)
        if all(contrast(c, g) >= need for g in grounds):
            return c
    return pole
def on(color):
    # texte posé sur une couleur pleine (bouton d'accent...)
    for c in (bg, text, "#000000", "#ffffff"):
        if contrast(c, color) >= 4.7:
            return c
    return max(("#000000", "#ffffff"), key=lambda c: contrast(c, color))

def atomic(path, data):
    path = os.path.realpath(path)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".lumishell.tmp"
    with open(tmp, "wb") as f:
        f.write(data)
    if os.path.exists(path):
        shutil.copymode(path, tmp)
    os.replace(tmp, path)

# ---------- Yapfast ----------
if has_yap:
    yid = "io.lumishell.wallpaper"
    selected = mix(bgAlt, accent, 0.20)
    hover = mix(bgAlt, accent, 0.09)
    edge = mix(surface, text, 0.13)
    surf = [bg, bgAlt, surface, surfaceHi, selected, hover, mix(bg, "#000000", 0.3)]
    colours = {
        "rail": mix(bg, "#000000", 0.15), "sidebar": bgAlt, "panel": bgAlt,
        "chat": bg, "stage": mix(bg, "#000000", 0.3), "raised": surface,
        "field": surface, "sunken": mix(bg, "#000000", 0.3),
        "account": surface, "actions": surface, "actions-hover": accent + "29",
        "card-button": surface, "card-button-hover": selected,
        "card-button-icon": readable(text, surf),
        "hover": hover, "active": selected, "row-hover": hover,
        "line": mix(bg, text, 0.10), "edge": edge, "outline": edge,
        "outline-chat": edge, "outline-field": mix(surface, accent, 0.32),
        "text": readable(text, surf), "secondary": readable(textDim, surf),
        "muted": readable(textDim, surf), "faint": mix(textDim, bg, 0.35),
        "accent": accent, "accent-hover": mix(accent, pole, 0.15),
        "on-accent": on(accent), "accent-soft": mix(bg, accent, 0.25),
        "accent-text": readable(accent, surf),
        # Garder la pastille native : un « mention-chip » explicite est validé
        # comme du texte mais sert de fond au lien dans les messages.
        "mentioned": mix(bg, accent, 0.07),
        "mentioned-hover": mix(bg, accent, 0.12),
        "link": readable(accent2, surf),
        "selection": accent + "59",
        "row-selected-text": readable(accent, surf),
        "live": success, "loud": warning,
        "button-default": surfaceHi, "button-default-hover": mix(surfaceHi, pole, 0.08),
        "tooltip": surfaceHi, "reply-spine": mix(surface, accent3, 0.65), "avatar": surface,
        "overlay": "#000000aa",
    }
    variant = "dark" if dark else "light"
    theme = {
        "theme_api": 1, "id": yid, "name": "LumiShell", "version": "1.1.0",
        "shape": {
            **{part: {"radius": 12} for part in
               ("button", "field", "composer", "card-button", "actions", "toast")},
            **{part: {"radius": 18} for part in
               ("menu", "dialog", "card", "picker", "popout")},
            "row": {"radius": 10, "inset": [6, 1]},
            "scrollbar": {"radius": 4, "width": 4, "hover_width": 8},
        },
        "type": {"headings": {"weight": 700}, "names": {"weight": 600}},
        "motion": {"quick": 120, "popup": 160, "curve": "ease-out"},
        "content": {"names": {"colours": "clamp"}, "embeds": "theme"},
        "description": "Couleurs du fond d'écran (LumiShell), régénéré à chaque changement.",
        "authors": ["LumiShell"], "license": "CC0-1.0", "source": "",
        "variants": {variant: {"base": "yap" if dark else "sakura", "colours": colours}},
    }
    atomic(os.path.join(yap_src, "theme.json"),
           (json.dumps(theme, indent=2, ensure_ascii=False) + "\n").encode())
    r = subprocess.run([has_yap, "theme", "install", yap_src, "--data-dir", yap_dir],
                       capture_output=True, text=True, timeout=60)
    if r.returncode != 0 or "Installed" not in r.stdout + r.stderr:
        sys.exit("Yapfast : thème refusé : " + (r.stdout + r.stderr).strip()[-400:])
    # Choisi une seule fois (si aucun thème n'est réglé), Yapfast fermé
    # pour ne pas voir layout.json réécrit à la fermeture.
    layout = os.path.join(yap_dir, "layout.json")
    if yap_running == "0" and os.path.exists(layout):
        with open(layout) as f:
            data = json.load(f)
        if not data.get("theme"):
            data["theme"] = "installed:" + yid
            atomic(layout, json.dumps(data, separators=(",", ":")).encode())
PY
    # Yapfast en direct : lancé avec --theme-dev, il relit le dossier du
    # thème deux fois par seconde et l'affiche par-dessus le thème choisi.
    # Lanceur utilisateur (prioritaire sur celui du paquet) avec l'option.
    YAP_DESKTOP=/usr/share/applications/io.github.yapfast.Yapfast.desktop
    if [ -f "$YAP_DESKTOP" ] && [ -f "$CACHE/yapfast-theme/theme.json" ]; then
        sed "s|^Exec=yapfast |Exec=yapfast --theme-dev \"$CACHE/yapfast-theme\" |" "$YAP_DESKTOP" \
            | write_file "$DATA/applications/io.github.yapfast.Yapfast.desktop"
    fi
fi

# --- Aurora (client Steam natif, egui) : thème déclaratif
# ~/.config/steaminrust/themes/lumishell/theme.toml. Rechargé en direct
# si « hot_reload_themes » est actif. Au premier passage, Aurora fermé
# et aucun thème choisi : on le sélectionne et on active le
# rechargement dans app.ron (jamais touché pendant qu'Aurora tourne,
# il réécrit ce fichier en quittant).
if command -v aurora >/dev/null 2>&1; then
    AURORA_CFG="$CONFIG/steaminrust"
    write_file "$AURORA_CFG/themes/lumishell/theme.toml" <<EOF
# Généré par LumiShell (apply-system-theme.sh) : réécrit à chaque fond d'écran.
[meta]
id = "lumishell"
name = "LumiShell"
version = "1.0.0"
author = "LumiShell"
description = "Palette LumiShell (statique ou extraite du fond d'écran), synchronisée automatiquement."

[theme]
base = "NEVKO"
dark = true

chrome = "$bg"
bg = "$bgAlt"
surface = "$(mix "$bgAlt" "$surface" 0.55)"
surface_hover = "$surfaceHi"
raised = "$surface"
border = "$(mix "$bgAlt" "$surface" 0.40)"

text = "$text"
text_dim = "$textDim"
text_faint = "$disabled_text"

accent = "$accent"
accent_2 = "$accent2"
on_accent = "$bg"

play = "$success"
online = "$accent3"
in_game = "$success"
away = "$warning"
danger = "$danger"
discount = "$(mix "$success" "$bg" 0.55)"

radius = 12
weight_preset = "balanced"
font_scale = 1.0
EOF
    AURORA_RON="$DATA/steaminrust/app.ron"
    if [ -f "$AURORA_RON" ] && ! pgrep -x aurora >/dev/null 2>&1 \
       && grep -q 'active_theme_id:None' "$AURORA_RON"; then
        replace_with "$AURORA_RON" sed -e 's/active_theme_id:None/active_theme_id:Some(\\"lumishell\\")/' \
            -e 's/hot_reload_themes:false/hot_reload_themes:true/' "$AURORA_RON"
    fi
fi

# --- VS Code / Code - OSS / VSCodium : workbench.colorCustomizations
# (rechargé en direct). Seules nos clés sont remplacées ; le fichier
# n'est pas touché s'il contient des commentaires (JSON non strict).
if command -v python3 >/dev/null 2>&1; then
    for vsdir in "$CONFIG/Code - OSS/User" "$CONFIG/Code/User" "$CONFIG/VSCodium/User"; do
        [ -d "$vsdir" ] || continue
        python3 -I - "$vsdir/settings.json" \
            "$bg" "$bgAlt" "$surface" "$surfaceHi" "$accent" "$accent2" "$text" "$textDim" \
            "$c0" "$c1" "$c2" "$c3" "$c4" "$c5" "$c6" "$c7" \
            "$c8" "$c9" "$c10" "$c11" "$c12" "$c13" "$c14" "$c15" <<'PY' || ko
import json, os, shutil, sys
path = os.path.realpath(sys.argv[1])
bg, bgAlt, surface, surfaceHi, accent, accent2, text, textDim = sys.argv[2:10]
ansi = sys.argv[10:26]
try:
    with open(path) as f:
        data = json.load(f)
except FileNotFoundError:
    data = {}
except ValueError:   # choix assumé, pas un échec : inutile de réessayer
    print("VS Code : settings.json contient des commentaires, ignoré", file=sys.stderr)
    sys.exit(0)
names = ["Black", "Red", "Green", "Yellow", "Blue", "Magenta", "Cyan", "White"]
colors = {
    "editor.background": bg, "editor.foreground": text,
    "editor.lineHighlightBackground": surface + "80",
    "editor.selectionBackground": accent + "40",
    "editorCursor.foreground": accent,
    "editorLineNumber.foreground": textDim + "80",
    "editorLineNumber.activeForeground": text,
    "editorWidget.background": bgAlt,
    "sideBar.background": bgAlt, "sideBar.foreground": text,
    "sideBarSectionHeader.background": bgAlt,
    "activityBar.background": bg, "activityBar.foreground": accent,
    "activityBar.inactiveForeground": textDim,
    "activityBarBadge.background": accent, "activityBarBadge.foreground": bg,
    "titleBar.activeBackground": bg, "titleBar.inactiveBackground": bg,
    "titleBar.activeForeground": text,
    "statusBar.background": bg, "statusBar.foreground": textDim,
    "statusBar.noFolderBackground": bg,
    "panel.background": bg, "panel.border": surfaceHi,
    "editorGroupHeader.tabsBackground": bgAlt,
    "tab.activeBackground": bg, "tab.inactiveBackground": bgAlt,
    "tab.activeForeground": text, "tab.inactiveForeground": textDim,
    "tab.activeBorderTop": accent, "tab.border": bgAlt,
    "focusBorder": accent, "button.background": accent, "button.foreground": bg,
    "badge.background": accent, "badge.foreground": bg,
    "progressBar.background": accent, "textLink.foreground": accent2,
    "input.background": surface, "dropdown.background": surface,
    "list.activeSelectionBackground": surfaceHi, "list.hoverBackground": surface,
    "list.inactiveSelectionBackground": surface,
    "quickInput.background": bgAlt,
    "terminal.background": bg, "terminal.foreground": text,
    "terminalCursor.foreground": accent,
}
for i, name in enumerate(names):
    colors["terminal.ansi" + name] = ansi[i]
    colors["terminal.ansiBright" + name] = ansi[i + 8]
cur = data.get("workbench.colorCustomizations")
if not isinstance(cur, dict):
    cur = {}
cur.update(colors)
data["workbench.colorCustomizations"] = cur
data.setdefault("workbench.colorTheme", "Default Dark Modern")
tmp = path + ".lumishell.tmp"
with open(tmp, "w") as f:
    json.dump(data, f, indent=4, ensure_ascii=False)
    f.write("\n")
if os.path.exists(path):
    shutil.copymode(path, tmp)
os.replace(tmp, path)
PY
    done
fi

# --- Firefox : thème « Système – automatique » = couleurs GTK.
# Firefox 122+ remplace par défaut les couleurs GTK par celles
# d'Adwaita : ce réglage (user.js, lu au démarrage) l'en empêche.
for ffroot in "$HOME/.config/mozilla/firefox" "$HOME/.mozilla/firefox"; do
    [ -f "$ffroot/profiles.ini" ] || continue
    sed -n 's/^Path=//p' "$ffroot/profiles.ini" | while IFS= read -r prof; do
        case "$prof" in /*) dir="$prof" ;; *) dir="$ffroot/$prof" ;; esac
        [ -d "$dir" ] || continue
        replace_block "$dir/user.js" "// LUMISHELL:DEBUT (généré, ne pas modifier)" "// LUMISHELL:FIN" <<'EOF'
user_pref("widget.gtk.libadwaita-colors.enabled", false);
EOF
    done
done

# --- Flatpak (Bottles, Flatseal, Sober...) : les applis sandboxées ne
# voient ni ~/.local/share/themes ni ~/.config/gtk-*. On leur ouvre ces
# dossiers en lecture seule (une fois, pour toutes les applis) ; le nom
# du thème GTK3 leur arrive déjà par le portail (gsettings).
if command -v flatpak >/dev/null 2>&1; then
    fp=$(flatpak override --user --show 2>/dev/null || true)
    for fs in xdg-data/themes xdg-config/gtk-3.0 xdg-config/gtk-4.0; do
        case "$fp" in
            *"$fs:ro"*) ;;
            *) flatpak override --user --filesystem="$fs:ro" >/dev/null 2>&1 || true ;;
        esac
    done
fi

# --- hyprlock (verrou de secours) : variables de couleur lues par
# hyprlock.conf (source = ...), relues à chaque lancement de hyprlock.
hl_rgba() { printf 'rgba(%s, %s)' "$(kde "$1")" "$2"; }
write_file "$CONFIG/lumishell/hyprlock-colors.conf" <<EOF
# Généré par LumiShell (apply-system-theme.sh) : réécrit à chaque fond d'écran.
\$lsBg = $(hl_rgba "$bg" 1.0)
\$lsSurface = $(hl_rgba "$surface" 0.85)
\$lsText = $(hl_rgba "$text" 1.0)
\$lsTextDim = $(hl_rgba "$textDim" 1.0)
\$lsAccent = $(hl_rgba "$accent" 0.85)
\$lsSuccess = $(hl_rgba "$success" 1.0)
\$lsDanger = $(hl_rgba "$danger" 1.0)
EOF

# --- Obsidian (Electron) : snippet CSS dans chaque coffre, rechargé en
# direct par Obsidian. Activation du snippet (appearance.json) une seule
# fois et seulement Obsidian fermé : il réécrit ce fichier en quittant.
obs_css() {
    cat <<EOF
/* Généré par LumiShell (apply-system-theme.sh) : réécrit à chaque fond d'écran. */
.theme-dark, .theme-light {
    --background-primary: $bg;
    --background-primary-alt: $bgAlt;
    --background-secondary: $bgAlt;
    --background-secondary-alt: $surface;
    --background-modifier-border: $border;
    --background-modifier-border-hover: $surfaceHi;
    --background-modifier-border-focus: $accent;
    --background-modifier-hover: $(rgba "$text" 0.07);
    --background-modifier-active-hover: $(rgba "$accent" 0.18);
    --background-modifier-form-field: $surface;
    --titlebar-background: $bgAlt;
    --titlebar-background-focused: $bgAlt;
    --ribbon-background: $bgAlt;
    --ribbon-background-collapsed: $bg;
    --tab-container-background: $bgAlt;
    --text-normal: $text;
    --text-muted: $textDim;
    --text-faint: $disabled_text;
    --text-accent: $accent;
    --text-accent-hover: $accent2;
    --text-on-accent: $bg;
    --text-selection: $(rgba "$accent" 0.30);
    --text-highlight-bg: $(rgba "$warning" 0.30);
    --interactive-normal: $surface;
    --interactive-hover: $surfaceHi;
    --interactive-accent: $accent;
    --interactive-accent-hover: $(mix "$accent" "$text" 0.15);
    --color-accent: $accent;
    --color-accent-1: $(mix "$accent" "$text" 0.15);
    --color-accent-2: $(mix "$accent" "$text" 0.30);
    --color-red: $danger;
    --color-green: $success;
    --color-yellow: $warning;
    --color-purple: $accent2;
    --color-cyan: $accent3;
    --h1-color: $accent;
    --h2-color: $accent2;
    --h3-color: $accent3;
    --link-color: $accent2;
    --link-external-color: $accent3;
}
EOF
}
OBS_JSON="$CONFIG/obsidian/obsidian.json"
if [ -f "$OBS_JSON" ] && command -v python3 >/dev/null 2>&1; then
    obs_running=0; pgrep -f 'obsidian/app\.asar' >/dev/null 2>&1 && obs_running=1
    python3 -I - "$OBS_JSON" <<'PY' | while IFS= read -r vault; do
import json, sys
try:
    for v in json.load(open(sys.argv[1])).get("vaults", {}).values():
        if v.get("path"): print(v["path"])
except Exception:
    pass
PY
        [ -d "$vault/.obsidian" ] || continue
        obs_css | write_file "$vault/.obsidian/snippets/lumishell.css"
        # marqueur par coffre : un snippet désactivé ensuite n'est pas réactivé
        mark="$CACHE/obsidian-$(printf '%s' "$vault" | md5sum | cut -c1-32)"
        [ "$obs_running" = 0 ] && [ ! -f "$mark" ] || continue
        if python3 -I - "$vault/.obsidian/appearance.json" <<'PY'
import json, os, shutil, sys
p = os.path.realpath(sys.argv[1])
try:
    with open(p) as f:
        data = json.load(f)
except FileNotFoundError:
    data = {}
except (OSError, ValueError):
    sys.exit("Obsidian : %s illisible, laissé tel quel" % p)
snips = data.setdefault("enabledCssSnippets", [])
if "lumishell" not in snips:
    snips.append("lumishell")
    tmp = p + ".lumishell.tmp"
    with open(tmp, "w") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
    if os.path.exists(p):
        shutil.copymode(p, tmp)
    os.replace(tmp, p)
PY
        then touch "$mark"; else ko; fi
    done
fi

# --- Spotify (Spicetify) : thème LumiShell (color.ini). Choisi une
# seule fois (marqueur) : si tu reviens à un autre thème Spicetify, ce
# choix est respecté. Couleurs recompilées sans relancer Spotify (-n) :
# visibles au prochain lancement de Spotify.
if command -v spicetify >/dev/null 2>&1; then
    # Spotify jamais lancé : spicetify échoue en écrivant ses erreurs sur stdout
    SPICE="$(timeout 10 spicetify path userdata 2>/dev/null)" && [ -d "$SPICE" ] || SPICE="$CONFIG/spicetify"
    h6() { printf '%s' "${1#\#}"; }
    write_file "$SPICE/Themes/LumiShell/color.ini" <<EOF
; Généré par LumiShell (apply-system-theme.sh) : réécrit à chaque fond d'écran.
[lumishell]
text               = $(h6 "$text")
subtext            = $(h6 "$textDim")
main               = $(h6 "$bg")
main-elevated      = $(h6 "$surface")
highlight          = $(h6 "$surface")
highlight-elevated = $(h6 "$surfaceHi")
sidebar            = $(h6 "$bgAlt")
player             = $(h6 "$bgAlt")
card               = $(h6 "$surface")
shadow             = 000000
selected-row       = $(h6 "$text")
button             = $(h6 "$accent")
button-active      = $(h6 "$(mix "$accent" "$text" 0.15)")
button-disabled    = $(h6 "$disabled_text")
tab-active         = $(h6 "$surfaceHi")
notification       = $(h6 "$accent")
notification-error = $(h6 "$danger")
misc               = $(h6 "$textDim")
EOF
    [ -f "$SPICE/Themes/LumiShell/user.css" ] \
        || printf '/* Thème LumiShell : couleurs dans color.ini */\n' | write_file "$SPICE/Themes/LumiShell/user.css"
    if [ ! -f "$CACHE/spicetify-chosen" ]; then
        timeout 60 spicetify config current_theme LumiShell color_scheme lumishell >/dev/null 2>&1 \
            && timeout 60 spicetify apply -n -q >/dev/null 2>&1 \
            && touch "$CACHE/spicetify-chosen" \
            || echo "Spicetify : apply a échoué (Spotify mis à jour ? essayer : spicetify backup apply)" >&2
    elif [ "$(timeout 10 spicetify config current_theme 2>/dev/null)" = LumiShell ]; then
        timeout 60 spicetify refresh -n -q >/dev/null 2>&1 || true
    fi
fi

if [ -f "$FAILED" ]; then
    rm -f "$FAILED" "$CACHE/system-theme.sum"
    echo "thème système appliqué en partie, nouvel essai au prochain passage" >&2
    exit 0
fi
echo "$sum" > "$CACHE/system-theme.sum"
echo "thème système appliqué (${gtk3_name:-GTK3 ignoré})"
