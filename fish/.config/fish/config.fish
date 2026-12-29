# Absent sur un Arch sans CachyOS
set -l cachy /usr/share/cachyos-fish-config/cachyos-config.fish
test -f $cachy; and source $cachy

# fish_add_path ne duplique pas l'entrée (cachyos-config l'ajoute déjà).
fish_add_path -g ~/.local/bin

if status is-interactive
    set -q EDITOR; or set -gx EDITOR nano
    # bat et fzf prennent les couleurs du terminal, donc du fond d'écran
    set -gx BAT_THEME ansi
    set -gx FZF_DEFAULT_OPTS '--color=base16 --height=45% --layout=reverse --border=rounded'

    # Ctrl+R : historique · Ctrl+T : fichiers · Alt+C : aller dans un dossier
    if type -q fzf
        if type -q fd
            set -gx FZF_CTRL_T_COMMAND 'fd --hidden --exclude .git'
            set -gx FZF_ALT_C_COMMAND 'fd --type d --hidden --exclude .git'
        end
        fzf --fish | source
    end
    # cd apprend les dossiers visités : « cd lumi » suffit ensuite, « cdi » pour choisir
    type -q zoxide; and zoxide init fish --cmd cd | source

    # Abréviations : remplacées par la commande entière avant exécution
    abbr -a c claude
    abbr -a cr claude --continue
    abbr -a gti git
    abbr -a gst git status -sb
    abbr -a gd git diff
    abbr -a gl git log --oneline -15
    abbr -a gpl git pull
    if type -q pacman
        abbr -a pi sudo pacman -S
    else if type -q rpm-ostree
        abbr -a pi brew install # rpm-ostree install : en dernier recours
    end
    abbr -a q exit
end

# Bazzite remplace fastfetch par un alias vers sa propre config. Ici : la nôtre,
# avec le nombre de rpm au lieu de pacman et le vrai disque (« / » y est une
# image en lecture seule, toujours pleine à 100 %).
if test -e /run/ostree-booted
    function fastfetch --wraps fastfetch
        set -l src ~/.config/fastfetch/config.jsonc
        set -l conf ~/.cache/fastfetch-anim/bazzite.jsonc
        if test -f $src; and begin; not test -s $conf; or test $src -nt $conf; end
            mkdir -p ~/.cache/fastfetch-anim
            sed -e 's/{pacman>4} {#90}pacman /{rpm>4} {#90}rpm /' \
                -e 's/{flatpak-all>2} {#90}flatpak        /{flatpak-all>2} {#90}flatpak {#0}· {brew>3} {#90}brew/' \
                -e 's/󰣇 système/ système/' \
                -e 's|"folders": "/"|"folders": "/var"|' $src >$conf
        end
        test -s $conf; and command fastfetch -c $conf $argv; or command fastfetch $argv
    end
end

# Fastfetch et une scène ASCII tirée au hasard (ANIM_SCENE pour choisir,
# ANIM_DUREE pour sa durée en secondes).
# Fish compile anim.c si besoin, puis l'anime jusqu'à la première commande.
function fish_greeting
    set -l ff ~/.config/fastfetch
    set -l bin ~/.cache/fastfetch-anim/anim
    if isatty stdout; and test -f $ff/anim.c
        if not test -x $bin; or test $ff/anim.c -nt $bin
            # Une compilation ratée n'est retentée que si anim.c change
            if not test -s $bin.log; or test $ff/anim.c -nt $bin.log
                mkdir -p (path dirname $bin)
                set -l tmp $bin.$fish_pid
                if cc -O3 -ffast-math -o $tmp $ff/anim.c -lm 2>$bin.log
                    mv -f $tmp $bin
                    echo -n >$bin.log # de simples avertissements
                else
                    rm -f $tmp
                    echo "anim.c ne compile pas, voir $bin.log" >&2
                end
            end
        end
    end
    if isatty stdout; and test -x $bin
        fastfetch --pipe false --logo-type none | $bin
    else
        fastfetch
    end
end

# Arrête l'animation avant la première commande, après sa dernière image.
function __ff_anim_stop --on-event fish_preexec
    for undo in $__ff_anim_undo
        eval $undo
    end
    set -e __ff_anim_undo
    set -q XDG_RUNTIME_DIR; or return
    set -l f $XDG_RUNTIME_DIR/fastfetch-anim.$fish_pid
    test -f $f; or return
    set -l pid (cat $f)
    # le fichier a pu survivre à l'animation, et son numéro resservir
    if string match -qr '^\d+$' -- "$pid"; and test "$(cat /proc/$pid/comm 2>/dev/null)" = anim
        kill $pid 2>/dev/null
        for i in (seq 10)
            test -f $f; or break
            sleep 0.02
        end
    end
    rm -f $f $f.ecran
end

# La fenêtre a changé de taille : anim a préparé l'écran entier à la nouvelle
# taille et réveille fish, qui l'affiche puis remet son invite en dessous.
# Vider le fichier dit à anim qu'elle peut reprendre.
function __ff_anim_resize --on-signal WINCH
    set -q XDG_RUNTIME_DIR; or return
    set -l f $XDG_RUNTIME_DIR/fastfetch-anim.$fish_pid.ecran
    test -s $f; or return
    read -lz page <$f
    printf %s $page
    # l'invite se redessine en remontant de sa propre hauteur
    set -l n (count (fish_prompt))
    set n (math $n + (commandline -L) - 2)
    test $n -gt 0; and string repeat -N -n $n \n
    echo -n >$f
    commandline -f repaint
end

# Les touches qui effacent l'écran ou peuvent le faire défiler l'arrêtent
# aussi, sinon elle se redessine par-dessus. Au premier affichage de l'invite :
# les liaisons de fish et des greffons sont alors en place. Elles sont rendues
# telles quelles à l'arrêt.
function __ff_anim_keys --on-event fish_prompt
    functions -e __ff_anim_keys
    for key in enter alt-enter shift-enter tab shift-tab up ctrl-p ctrl-l ctrl-r ctrl-t alt-c ctrl-v
        set -l undo
        bind --user $key 2>/dev/null | read -lat b
        if test "$b[2]" = $key
            set b $b[3..]
            set undo "bind $key $(string escape -- $b | string join ' ')"
        else
            bind --preset $key 2>/dev/null | read -at b
            test "$b[3]" = $key; or continue
            set b $b[4..]
            set undo "bind --erase $key"
        end
        bind $key __ff_anim_stop $b
        set -ga __ff_anim_undo $undo
    end
end

# Réglages propres à ce PC, hors du dépôt
test -f ~/.config/fish/local.fish; and source ~/.config/fish/local.fish
true
