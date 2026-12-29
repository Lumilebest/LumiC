# LumiC

Dotfiles perso pour **CachyOS** (Arch Linux : partiel) et **Bazzite** (voir plus bas) : Hyprland (config en Lua) et
**LumiShell**, une barre et un shell complets écrits en QML avec
[Quickshell](https://quickshell.org).

Le même dépôt sert au PC fixe (NVIDIA, deux écrans) et au portable (Intel) :
la config Hyprland détecte la machine toute seule.

## Contenu

Chaque dossier est un paquet [GNU Stow](https://www.gnu.org/software/stow/),
lié dans `~` par `download.sh`.

| Paquet       | Contenu                                                      | Lié vers                     |
|--------------|--------------------------------------------------------------|------------------------------|
| `hypr`       | `hyprland.lua`, `hypridle.conf`, `hyprlock.conf`, `xdph.conf` | `~/.config/hypr/`            |
| `quickshell` | LumiShell : barre, menus, lanceur, verrou, notifications     | `~/.config/quickshell/bar/`  |
| `fish`       | `config.fish` (accueil fastfetch animé, fzf, zoxide, abréviations) | `~/.config/fish/`      |
| `kitty`      | `kitty.conf` (police, onglets, panneaux, raccourcis)         | `~/.config/kitty/`           |
| `fastfetch`  | config + logo animé (`anim.c`, compilé au premier lancement) | `~/.config/fastfetch/`       |
| `fonts`      | Manrope, la police de LumiShell (licence OFL)                | `~/.local/share/fonts/`      |
| `wallpaper`  | fonds d'écran (les captures d'écran ne sont pas versionnées) | `~/Pictures/Wallpaper/`      |

L'accueil de fish affiche les neuf scènes animées dans un ordre aléatoire, sans répétition avant la fin du cycle : `arch`, `saturne`, `trou-noir`, `orbe`, `noeud`, `galaxie`, `quasar`, `supernova` et `foret`. Pour en choisir une : `env ANIM_SCENE=galaxie fish`. Elles sont dessinées en braille ; `ANIM_STYLE` impose un autre style de caractères (`braille`, `blocs`, `barres`, `points`, `trames` ou `ascii`). L’animation tourne sans limite de temps jusqu’à la première commande, à Ctrl+L ou à la fermeture du terminal. Pour limiter sa durée en secondes, utilise par exemple `env ANIM_DUREE=30 fish`. La taille du dessin et la place des infos suivent celle de la fenêtre, même en cours de route, jusqu'à la première commande.

`sddm/` n'est pas un paquet Stow : c'est l'écran de connexion, installé dans
le système par `sddm/install.sh` (appelé par `download.sh`). De même,
`plymouth/` est l'écran de démarrage, installé par `plymouth/install.sh`.

À la racine :

- `download.sh` : installation complète, sur CachyOS comme sur Bazzite (voir plus bas) ;
- `bazzite/` : installeur et liste de paquets de Bazzite ; `lib/` : code commun aux deux installeurs ;
- `paquet.txt` : liste des paquets à installer (dépôts officiels, AUR notés `aur:<nom>` et applications Flathub notées `flatpak:<ID>`) ;
- `export-paquet.sh` : régénère `paquet.txt` à partir des paquets installés explicitement et des applications Flatpak. Les lignes propres à l'autre PC sont gardées : pour retirer un paquet, efface sa ligne.

## Installation

```bash
git clone git@github.com:Lumilebest/LumiC.git ~/LumiC
cd ~/LumiC
./download.sh
```

Le dépôt est privé : il faut une clé SSH ajoutée au compte GitHub (ou
`gh auth login`, puis `gh repo clone Lumilebest/LumiC ~/LumiC`).

À lancer en utilisateur normal (pas en root) : le mot de passe sudo est
demandé une seule fois, sauf s'il y a des paquets AUR à installer. Dans ce cas
leurs PKGBUILD s'affichent pour relecture et sudo le redemande à chaque
installation. Le script :

1. met le système à jour ;
2. installe les paquets de `paquet.txt` (dépôts officiels, AUR via `yay`, puis Flatpak depuis Flathub) ;
3. lie chaque paquet avec `stow`, en mettant de côté les fichiers réels qui
   gêneraient (par exemple le `hyprland.conf` généré au premier lancement de Hyprland) ;
4. met fish comme shell par défaut, active SDDM et les services utilisés par la barre (NetworkManager…) ;
5. affiche un résumé des réussites et des échecs.

Sans carte NVIDIA, les paquets NVIDIA et CUDA de la liste sont ignorés ; de
même pour Limine si ce n'est pas le chargeur de démarrage installé. Sur un Arch
sans les dépôts CachyOS, les paquets de CachyOS sont signalés introuvables.

Il peut être relancé : ce qui est déjà en place est ignoré, mais le système est
mis à jour à chaque fois. Un nouveau dossier à lier s'ajoute à `STOW_PACKAGES`
dans `download.sh`.

## Installation sur Bazzite

Mêmes commandes : `download.sh` reconnaît Bazzite (45, bureau KDE) et passe par
`bazzite/install.sh`. `/usr` y est en lecture seule, donc **deux passages** :

1. `./download.sh` ajoute Hyprland, Quickshell, kitty, SDDM… au système
   (`rpm-ostree`), installe les outils Homebrew et les applications Flatpak, lie
   les dotfiles et met fish par défaut ;
2. redémarre, puis relance `./download.sh` : il active l'écran de connexion SDDM ;
3. redémarre et choisis la session **Hyprland**. Plasma reste disponible.

À savoir :

- Si Bazzite est déjà en train de se mettre à jour, le script attend la fin. Si un
  paquet système en bloque d'autres, il ajoute ceux qui passent et écrit les
  détails dans `~/.cache/lumic-bazzite-erreur.txt`.
- **Hyprland et Quickshell viennent d'un dépôt COPR** tenu par un particulier
  (`lionheartp/Hyprland`), Fedora ne les fournit pas. S'il prend du retard sur
  une nouvelle version de Fedora ou de Qt, la mise à jour du système attend.
- **Liste des paquets** : `bazzite/paquet-bazzite.txt` (`rpm:`, `brew:`, `cask:`,
  `flatpak:`), à modifier à la main. Les applications sans équivalent (Yapfast,
  Aurora, PINCE…) y sont notées en commentaire.
- **`lumic-xwayland.rpm`, `lumic-fonds.rpm`** : paquets vides qui déclarent à
  Hyprland le Xwayland de Bazzite, et à SDDM ses fonds d'écran. Sources : les
  `.spec` à côté.
- **Écran de démarrage** : facultatif, `./download.sh --plymouth`. Il fait
  refabriquer l'image de démarrage à chaque mise à jour, donc plus lente.
- **Revenir en arrière** : choisir l'entrée précédente au démarrage, ou
  `rpm-ostree rollback`. Écran de connexion d'origine : `sddm/install.sh --remove`.

## Raccourcis principaux

| Touches                       | Action                                     |
|-------------------------------|--------------------------------------------|
| `Super + Q`                   | Terminal (kitty)                           |
| `Super + Espace`              | Lanceur d'applications                     |
| `Super + V`                   | Historique du presse-papiers               |
| `Super + E`                   | Gestionnaire de fichiers (Dolphin)         |
| `Super + C`                   | Fermer la fenêtre                          |
| `Super + F`                   | Plein écran                                |
| `Super + Shift + F`           | Agrandir en gardant la barre               |
| `Super + T`                   | Fenêtre flottante                          |
| `Super + Shift + flèches`     | Déplacer la fenêtre                        |
| `Super + Ctrl + flèches`      | Redimensionner la fenêtre                  |
| `Super + L`                   | Verrouiller l'écran                        |
| `Super + P`                   | Profil d'énergie suivant                   |
| `Super + 1…9`                 | Aller au bureau N                          |
| `Super + Shift + 1…9`         | Envoyer la fenêtre au bureau N             |
| `Super + Tab`                 | Revenir au bureau précédent                |
| `Super + ,`                   | Écran suivant                              |
| `Super + S`                   | Bureau spécial (scratchpad)                |
| `Super + =`                   | Loupe ×2, second appui : retour normal     |
| `Impr`                        | Capture d'une zone (fichier + presse-papiers) |
| `Super + Impr`                | Capture de tout l'écran                    |
| `Super + Shift + Impr`        | Capture de la fenêtre active               |
| `Ctrl + Alt + Shift`          | Disposition clavier FR ⇄ US                |
| `Super + M` deux fois         | Quitter Hyprland                           |

La liste complète est dans [`hypr/.config/hypr/hyprland.lua`](hypr/.config/hypr/hyprland.lua).

## Terminal (kitty + fish)

Mêmes réglages sur chaque PC, couleurs tirées du fond d'écran. Pour un réglage
propre à une machine : `~/.config/kitty/local.conf` ou `~/.config/fish/local.fish`
(hors du dépôt).

| Touches                       | Action                                     |
|-------------------------------|--------------------------------------------|
| `Ctrl + C`                    | Copier la sélection, sinon interrompre     |
| `Ctrl + Shift + V`            | Coller                                     |
| `Ctrl + Shift + T`            | Nouvel onglet, même dossier                |
| `Ctrl + Tab`                  | Onglet suivant                             |
| `Ctrl + Shift + Entrée`       | Diviser le terminal, même dossier          |
| `Ctrl + Shift + flèches`      | Changer de panneau                         |
| `Ctrl + Shift + Z`            | Agrandir le panneau / revenir              |
| `Ctrl + Shift + Alt + Z`      | Remonter à l'invite précédente             |
| `Ctrl + R`                    | Chercher dans l'historique                 |
| `Ctrl + T` / `Alt + C`        | Chercher un fichier / aller dans un dossier |

`cd` retient les dossiers visités (zoxide) : `cd lumi` suffit ensuite, `cdi`
ouvre une liste. Abréviations : `c` (claude), `cr` (claude --continue), `gst`,
`gd`, `gl`, `gpl` (git), `pi` (installer un paquet : pacman, ou brew sur Bazzite), `q` (quitter).

## LumiShell

La barre, ses menus et ses services sont documentés dans
[`quickshell/.config/quickshell/bar/README.md`](quickshell/.config/quickshell/bar/README.md) :
dépendances, architecture, thème dynamique (couleurs tirées du fond d'écran
et appliquées à GTK, Qt, kitty, btop et aux bordures Hyprland), écran de
verrouillage, mises à jour, performances.

## Écran de connexion (SDDM)

Même allure que le verrou et la barre, avec la palette et le fond d'écran du
moment. Le shell le met à jour tout seul, sans sudo.

- **Personnaliser** : `quickshell/.config/quickshell/bar/config/sddm.conf`
  (fond, flou, horloge, position, barre, couleurs…). Enregistrer suffit.
- **Aperçu** : `sddm/preview.sh`.
- **Installer** ou réinstaller après une modification des `.qml` : `sddm/install.sh`
  (`--remove` pour revenir au thème par défaut).

## Écran de démarrage (Plymouth)

Thème `lumikill`, dans l'esprit d'ULTRAKILL (images originales) : terminal
rouge sang, avec une version pour l'arrêt et le redémarrage.

- **Aperçu** sans redémarrer : `plymouth/preview.sh` (ou `shutdown`, `reboot`, `password`).
- **Changer les textes** : `plymouth/make-assets.py` (demande `python-pillow`),
  puis `plymouth/install.sh`.
- **Revenir au thème d'avant** : `plymouth/install.sh --remove`.
- **Démarrer sans l'écran animé** (dépannage) : retirer `splash` de la ligne
  du noyau dans le menu de démarrage.

## Notes

- **PC fixe ou portable** : `hyprland.lua` considère la machine comme le PC
  fixe si `/proc/driver/nvidia/version` existe. Cela règle les écrans
  (DP-1 240 Hz + DP-3 ultrawide, ou eDP-1), les variables NVIDIA, le VRR et le tearing.
- **Modifier la config** : `~/.config/hypr/hyprland.lua` et `~/.config/quickshell/bar`
  sont des liens vers ce dépôt. On édite directement les fichiers du dépôt.
- **Mettre à jour la liste des paquets** : `./export-paquet.sh`, puis commiter `paquet.txt`.
