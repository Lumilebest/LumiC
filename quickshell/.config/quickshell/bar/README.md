# LumiShell

Barre système + notifications pour Hyprland, construite avec Quickshell (QML).

## Dépendances

- `quickshell` (git.outfoxxed.me/quickshell/quickshell)
- NetworkManager — Wi-Fi, piloté par D-Bus via le module natif `Quickshell.Networking` ; `nmcli` seulement pour ce que l'API ne couvre pas (`scripts/wifi.sh`)
- `bluetoothctl` / BlueZ — Bluetooth natif via Quickshell.Bluetooth
- `brightnessctl` — luminosité
- `hypridle` — verrouillage / extinction / veille automatiques
- `hyprlock` — verrou de secours si le shell plante pendant le verrouillage
- `wlsunset` (ou `gammastep`) — lumière nocturne
- `libvips` (ou `imagemagick` en repli) + `python` — miniatures et palette du
  fond d'écran (thème dynamique)
- `playerctl` — touche Stop média
- `powerprofilesctl` — profils énergétiques
- `checkupdates` + `pacdiff` (pacman-contrib) — mises à jour disponibles ; `scripts/check-updates.sh` lance toutes les sources en parallèle
- `notify-send` (libnotify) — notification quand de nouvelles MAJ / une news Arch apparaissent
- `awww` / `awww-daemon` — fond d'écran
- `zenity` (ou `kdialog` en repli) — sélecteur de dossier natif pour
  choisir où chercher les fonds d'écran, depuis le bouton "Parcourir"
  du module Wallpaper
- `pkexec` (polkit) — élévation de privilèges pour relancer les
  services systemd système en échec (module Systemd)
- `cliphist` + `wl-clipboard` — historique du presse-papiers (service
  `Clipboard.qml` + overlay `ClipboardLauncher.qml`, Super+V).
  Nécessite `wl-paste --watch cliphist store` lancé une fois au
  démarrage de la session (voir section Installation)
- Launcher d'applications (Super+Espace) : **aucune dépendance** — lit les
  `.desktop` via `Quickshell.DesktopEntries` (API native). Les icônes
  utilisent le thème d'icônes système déjà installé (Papirus, etc.) ;
  sans thème d'icônes, une icône générique de repli s'affiche.
- `cava` (Console Audio Visualizer for ALSA) — visualiseur audio
  factuel du module Son, lancé à la demande (uniquement popup ouvert),
  lit `config/cava.conf`, sortie brute ASCII sur stdout
- `nvidia-smi` (optionnel, détection auto) — stats GPU Nvidia
- `lspci` (paquet `pciutils`) — détection du vendor GPU (Nvidia/AMD/Intel)
- `intel_gpu_top` (optionnel, paquet `intel-gpu-tools`) — charge GPU
  Intel iGPU ; sans lui, seule la VRAM/température restent indisponibles
  pour Intel (pas d'erreur, juste moins de détail)
- `curl` — météo via wttr.in
- `jq` — recherche de paquets AUR (`scripts/search-packages.sh`)
- `fakeroot` — pré-téléchargement des mises à jour, sans root
- `qt6-multimedia` — sons de l'interface (`services/Sounds.qml`)
- `kitty` — journal d'un service en échec, applications en terminal du lanceur
- `gamemode` (optionnel) — détection des jeux (`services/GameMode.qml`)
- Police Nerd Font pour les glyphes de la barre
- Police "Manrope" — fournie par le dépôt (paquet stow `fonts`, licence OFL).
  Appliquée par `ui/Text.qml` : tout fichier qui affiche du texte met
  `import qs.ui` en DERNIER import. (`Qt.application.font` est en lecture
  seule en QML, y écrire ne fait rien.)
- Qt Quick 6.5+ pour `QtQuick.Effects` (`MultiEffect`, natif, utilisé
  pour le flou de fond et le masque circulaire du module Son — aucun
  paquet supplémentaire à installer, inclus dans Qt Quick standard)

## Installation

Le shell vit dans le dépôt de dotfiles LumiC (paquet stow `quickshell`) et
est lié en `~/.config/quickshell/bar` par `download.sh`. Lancement :

```bash
qs -p ~/.config/quickshell/bar
```

Démarrage automatique (extrait de `hypr/.config/hypr/hyprland.lua`) :
```lua
hl.on("hyprland.start", function ()
   -- QSG_RENDER_LOOP=basic : démarrage ~3x moins coûteux en CPU (NVIDIA)
   hl.exec_cmd("QSG_RENDER_LOOP=basic qs -p \"$HOME/.config/quickshell/bar\"")
   hl.exec_cmd("wl-paste --type text --watch cliphist store")
   hl.exec_cmd("wl-paste --type image --watch cliphist store")
   -- relancé s'il s'arrête : sans lui, plus de verrou automatique
   hl.exec_cmd("while hyprctl version >/dev/null 2>&1; do hypridle; sleep 2; done")
end)
```
Les commandes IPC s'appellent toutes avec `qs -p ~/.config/quickshell/bar ipc call …`.
Le flou des calques est défini dans `hyprland.lua` (règle `lumishell-glass`).

## Écran de verrouillage (Super+L)

Verrou natif Quickshell (`ext-session-lock` + PAM), mot de passe obligatoire :
`qs -p ~/.config/quickshell/bar ipc call lock lock` (bind Super+L). Verrouillage
auto par `hypridle` (`hypr/.config/hypr/hypridle.conf` : luminosité baissée à 5 min,
verrou à 10 min, écran éteint à 11 min, veille à 30 min).
Veille auto on/off : tuile « Veille auto » du panneau Contrôle (⚙) ou
`qs -p ~/.config/quickshell/bar ipc call idle toggle` (verrou `systemd-inhibit`,
`services/Idle.qml` ; état gardé entre redémarrages).
Aucun déverrouillage par IPC. Config : `config/lock.json` (rechargement à chaud),
PAM : `pam/lumishell-lock`. Modules : un fichier `modules/lock/widgets/<Nom>.qml`
puis son nom dans `"widgets"` (Clock, Weather, Media, Battery, Notifications fournis).
`"showMediaTitle": true` y affiche le titre et la pochette du média (masqués par défaut).
Secours si le shell plante verrouillé : Super+L repose un verrou (hyprlock si
le shell ne répond plus). En dernier recours, TTY (Ctrl+Alt+F3) puis
`hyprctl --instance 0 dispatch 'hl.dsp.exec_cmd("hyprlock")'`.

Le thème hyprlock assorti (`hypr/.config/hypr/hyprlock.conf` dans le dépôt) est
lié en `~/.config/hypr/hyprlock.conf` via le paquet stow `hypr`.

## Lanceur d'applications (Super+Espace) & presse-papiers (Super+V)

100% natif Quickshell, **aucune dépendance à rofi** : les deux
fonctionnalités sont des overlays plein écran (`components/OverlayFrame.qml`),
focus clavier exclusif, navigation ↑/↓/Entrée/Échap (mutualisée dans
`components/SearchOverlayKeys.qml`), fermeture au clic extérieur.

- **Launcher** (`modules/launcher/Launcher.qml`) : indexe les
  applications via `Quickshell.DesktopEntries` (lecture native des
  `.desktop`, zéro dépendance externe), recherche substring puis
  fuzzy (sous-séquence) sur nom/description/mots-clés, historique
  d'usage persistant (`~/.config/lumishell/store.json`, plafonné à
  200 entrées et purgé des apps désinstallées — les apps les plus
  lancées remontent en tête). Calculatrice intégrée : taper une
  expression (`12*4+1`) affiche le résultat en tête de liste, Entrée
  le copie dans le presse-papiers.
  IPC : `qs -p ~/.config/quickshell/bar ipc call launcher toggle` (aussi `open`/`close`).
- **Presse-papiers** (`modules/launcher/ClipboardLauncher.qml`) :
  remplace `cliphist list | rofi -dmenu | cliphist decode | wl-copy`.
  Réutilise `services/Clipboard.qml` (même source que le module de la
  barre) avec filtre texte en direct, suppression d'une entrée (✕) ou
  de tout l'historique.
  IPC : `qs -p ~/.config/quickshell/bar ipc call clipboard toggle` (aussi `open`/`close`).

- **Commandes Linux** (`modules/launcher/CommandSheet.qml`) : aide-mémoire (fichiers, pacman, yay, git), un clic
  copie la commande. Contrôle > Commandes Linux, ou IPC `commands toggle`. Les commandes sont dans `sections`.

Les deux premiers restent utilisables en parallèle du module presse-papiers de
la barre (icône 󰆒, popup ancré) — ce dernier reste pratique pour un
accès rapide à la souris sans quitter le contexte de la barre.

## Architecture

```
bar/
├── shell.qml              # point d'entrée minimal : charge main/Main.qml, ou la copie de secours
├── main/Main.qml          # le shell : lie la barre à l'écran choisi, crée les fenêtres
├── services/               # singletons: état système, un seul FileView/timer par source
│   ├── AppLauncher.qml       # index des apps (DesktopEntries), recherche, calculatrice, historique d'usage borné
│   ├── Theme.qml             # source de vérité du thème — statique OU dynamique (voir section Thème dynamique)
│   └── DynamicTheme.qml      # pilote l'extraction de palette (scripts/extract-theme.sh) à chaque changement de fond
├── modules/
│   ├── bar/                 # pills cliquables de la barre (3 îlots)
│   ├── panels/               # contenu des popups (CPU, WiFi, Sound, etc.)
│   ├── osd/                  # toasts + OSD volume/luminosité
│   └── launcher/             # Launcher.qml (apps+calc), ClipboardLauncher.qml, CommandSheet.qml (aide-mémoire) — overlays plein écran
├── components/              # Pill, Island, GlassCard, Marquee, IconButton, OverlayFrame, SearchOverlayKeys
│   └── GlassCard.qml         # surface glassmorphism partagée (dégradé translucide + bordure lumineuse + ombre douce)
├── ui/Text.qml              # type Text du shell : police et chiffres à largeur fixe
├── scripts/                 # apply-system-theme.sh, check-updates.sh, launch-update.sh, update-session.sh, remove-orphans.sh, install-package.sh, pty-keep.py, extract-theme.sh
└── config/theme.json         # thème statique de repli (violet pastel), utilisé si le thème dynamique est désactivé
```

### Règles visuelles

- Largeurs de menu : `Theme.menuS` / `menuM` / `menuL`, rien d'autre.
- Tailles de texte : 11, 12, 13, 14, 16, 20, 28, 40 (64 pour la grande horloge).
- Arrondis : `Theme.radius` (menus, tuiles) et `Theme.radiusS` (boutons,
  champs, lignes) ; seuls les jauges, cercles et pilules y échappent.
- Icônes nues, sans pastille ; la couleur signale un état.
- Bascules : `Components.Switch`, jamais redessinées.
- Barre : jauges et icônes ; les chiffres n'apparaissent qu'en alerte, ou
  toujours avec Contrôle > Chiffres.

### Modules contextuels (n'apparaissent que si utiles)

- `MediaModule` (dans le bouton central, `ClockModule`) — lecture MPRIS en cours :
  titre au-dessus de l'artiste, progression en anneau autour de la pochette ;
  l'horloge se réduit alors à hh:mm. L'îlot central n'est qu'un seul bouton :
  clic = menu central, clic milieu = suivant (« ne pas déranger » sans lecture),
  molette = piste suivante / précédente.
- `PrivacyModule` (îlot droit) — clic = couper le micro ; micro orange / écran et webcam rouges quand une appli
  enregistre le micro ou capture l'écran (nœuds Pipewire, sans polling ;
  cava et les vu-mètres sont ignorés).

- `KeyboardModule` (îlot droit) — disposition FR/US (événement Hyprland
  `activelayout`, sans polling) + témoin Verr. Maj (LED sysfs, ne prend aucune
  place quand il est éteint). Clic = disposition suivante.
- `WorkspaceModule` — pilule active « liquide » (bords animés séparément :
  elle s'étire vers le bureau visé puis se resserre), molette cumulée par cran
  (pavé tactile sûr), repère du bureau spécial (points estompés + puce, clic
  ou molette = refermer). `TrayModule` masque les icônes passives.

- `WorkspaceModule` affiche aussi les icônes des applis (3 max, dédoublonnées)
  de chaque bureau occupé ; un bureau vide reste un point.
- `GameModule` (îlot droit) — visible quand un jeu tourne sous GameMode
  (`gdbus monitor`, sans polling) ou quand le mode jeu est actif. Clic = mode jeu
  (`services/GameMode.qml` : animations, flou, ombres, arrondis, gaps coupés,
  valeurs d'origine sauvées dans Store et restaurées à l'identique). Aussi en
  tuile dans le panneau Contrôle.
- `SystemdModule` (îlot gauche) — services systemd en échec (système +
  utilisateur), invisible si tout va bien ; popup Redémarrer / Journal / Ignorer.
- Notifications (`NotificationsX`) : code 2FA détecté → bouton « copier » sur le
  toast (qui reste 15 s) et dans l'historique ; silence auto (plein écran, jeu
  GameMode, partage d'écran — les notifs critiques passent), tuile « Silence
  auto » ou clic milieu sur le badge jeu. `services/Privacy.qml` partage la
  détection micro / écran.

Hyprland tourne en config **Lua** : tout `Hyprland.dispatch(...)` doit passer
la syntaxe `hl.dsp.*` (ex. `"hl.dsp.focus({ workspace = 3 })"`), l'ancienne
syntaxe (`"workspace 3"`, `exit`) est refusée. `hyprctl keyword` n'existe plus :
pour changer une option, envoyer une fonction Lua,
`hyprctl dispatch 'function() hl.config({ general = { gaps_in = 0 } }) end'`.
Au démarrage du shell, `Hyprland.focusedWorkspace` et `activeToplevel` restent
vides jusqu'au premier changement de focus : prévoir un repli
(`focusedMonitor.activeWorkspace`, toplevel `activated`).

## Thème dynamique (adapté au fond d'écran)

Le shell peut dériver automatiquement sa palette (fond, accents, texte)
des couleurs dominantes du fond d'écran actif, au lieu d'un thème fixe.

- **Activation** : onglet Fond d'écran → chip "Adapté au fond d'écran" /
  "Thème fixe" (persisté dans `store.json`, actif par défaut).
- **Couleur d’accent** dans les réglages du fond d’écran propose trois
  pastilles. « Auto » privilégie la famille de teintes la plus présente.
  Les deux autres reprennent des teintes distinctes ou des nuances voisines
  si la photo manque de couleurs. Le rang choisi est mémorisé et suit les
  changements de fond, y compris dans les applications synchronisées.
- **Déclenchement** : automatique à chaque changement de fond d'écran
  (`WallpaperX.setWallpaper()` → après la transition `awww` → `DynamicTheme.extractFrom()`).
- **Extraction** (`scripts/extract-theme.sh` + `extract-theme.py`) : image
  réduite à 128 px par `vips` (repli ImageMagick), puis analyse
  perceptuelle OKLab / OKLCH en Python, bibliothèque standard seulement
  (k-means, familles de teintes, contrastes WCAG garantis). Le résultat
  est mis en cache dans `~/.cache/lumishell/palettes`.
- **Application** : `DynamicTheme.qml` écrit le résultat dans
  `~/.config/lumishell/dynamic-theme.json`, que `Theme.qml` surveille (`FileView`).
  Chaque couleur exposée a un `Behavior on <color>` — changer le thème
  anime en douceur (650ms) absolument tout le shell, puisque la quasi-
  totalité des composants lisent directement `Services.Theme.xxx`.
- **Repli** : si l'extraction échoue ou que le thème dynamique est
  désactivé, `Theme.qml` retombe sur `config/theme.json` (palette violet
  pastel d'origine).

### Yapfast

Le thème natif LumiShell reprend la palette active, les arrondis des
menus et les transitions courtes de la barre. Le salon actif et les
mentions suivent la couleur d’accent. Les liens utilisent le deuxième
accent et les fils de réponse le troisième.

Le lanceur du menu d’applications utilise `--theme-dev` pour actualiser
les couleurs en direct. Si Yapfast était déjà ouvert, relancez-le depuis
ce menu. Pour un lancement direct, sélectionnez **LumiShell** dans les
réglages d’apparence de Yapfast.

## Style visuel : matière visqueuse + tailles adaptatives

- **`components/BarGoo.qml`** : la barre et ses menus sont une seule matière.
  Les îlots se raccordent au bord de l'écran par des congés lisses, et un menu
  sort de la barre d'un seul bloc, sur toute sa largeur. Près d'un bord d'écran
  il s'y colle ; près du bord de son îlot il s'aligne dessus (`targetSpan`). La fenêtre de la barre
  et celle du menu reçoivent les mêmes formes (`PopupManager.island*`,
  `drop`) dans le même repère : aucune couture entre les deux.
- **`components/Goo.qml`** (`shaders/goo.frag`) : la brique de base, jusqu'à 5
  formes qui se soudent en s'approchant. `k` = viscosité, `film` = bord
  de l'écran, `gloss` = contour. Sert aussi au bureau actif et aux curseurs.
- **Menus** : tous construits pareil. `PanelHeader` (petit libellé, info
  principale en grand, action à droite), puis des tuiles (`GlassTile`).
  `ChipRow` = choix à pastille glissante, `IconBadge` = pastille ronde (icône
  ou logo d'une appli), `RoundButton` = bouton rond, `ProcRow` = processus.
- **Barre** : `BarRing` = icône cerclée par sa valeur (CPU, GPU, RAM, volume,
  comme la pochette du média), `BarBadge` = compteur ou code court.
- **`components/LoadGauge.qml`** (`shaders/liquid.frag`) : disque qui se
  remplit ; la vague ne bouge que quand la valeur change.
- Shaders modifiés : relancer `shaders/build.sh` (paquet `qt6-shadertools`).
  Les `.qsb` compilés sont versionnés, rien à installer pour s'en servir.
- Rien ne tourne au repos : la matière n'est redessinée que si elle bouge.
- **Tailles adaptatives** : les pills de la barre (`components/Pill.qml`)
  et les îlots (`components/Island.qml`) dérivent leur largeur du
  contenu réel (`row.implicitWidth + marge`) avec un `Behavior on
  implicitWidth` — un changement de texte (ex: 9% → 10% de batterie)
  anime la largeur plutôt que de sauter brutalement. Les popups animent
  leur hauteur selon le contenu chargé (`SharedPopup.resolvedHeight`).
- **Transitions systématiques** : toute couleur/taille/position qui
  change conditionnellement (seuils de charge CPU/RAM/batterie,
  sélection clavier du launcher, état connecté/déconnecté...) a un
  `Behavior` associé — rien ne doit sauter de façon abrupte.

## Corrections issues d'un audit de sécurité et de conformité API

- **Bouton play/pause** : `MediaX.qml` appelait une méthode
  `togglePlaying()` inexistante dans l'API MPRIS de Quickshell.
  `isPlaying` est en réalité une propriété settable directement
  (confirmé par la documentation officielle). Corrigé, gardé par
  `canTogglePlaying`.
- **Fond flouté + disque rond (module Son)** : remplacés par
  `ClippingRectangle` (`Quickshell.Widgets`), le composant natif prévu
  pour le clip aux coins arrondis par shader — plus fiable et moins
  coûteux que le montage manuel `MultiEffect.maskEnabled` utilisé
  auparavant.

- **Popups ne se ferment plus lors d'une capture d'écran** :
  l'ancien `Popup.qml` (remplacé par `SharedPopup.qml`) utilisait `grabFocus` (protocole `xdg_popup`
  standard), qui ferme le popup à toute perte de focus clavier — y
  compris un raccourci global sans rapport comme une capture d'écran
  (grim, hyprshot...). Remplacé par `HyprlandFocusGrab`
  (`hyprland_focus_grab_v1`), qui ne se désarme que sur un vrai
  clic/touch en dehors du popup — c'est le pattern explicitement
  recommandé par la documentation officielle de `PopupWindow` pour
  Hyprland.

- **Bug de dimensionnement circulaire (module central, fonds d'écran,
  notifications)** : plusieurs panels avaient `height: parent.height - X`
  dans un `Column` racine, alors que `parent` était ce `Column`
  lui-même — sa hauteur dépend de la somme de ses enfants, dont ce
  même calcul faisait partie. Cette boucle se stabilisait
  silencieusement à une valeur incohérente, causant débordements et
  grilles vides. Corrigé en fixant un `implicitWidth`/`implicitHeight`
  explicite sur `CenterPanel.qml`, `WallpaperTab.qml` et
  `NotificationsTab.qml`, cohérent avec les dimensions réelles du
  popup (720×580).
- **`HyprlandFocusGrab` inactif** : le binding réactif `active:
  root.visible` s'exécutait avant que la fenêtre popup soit vraiment
  mappée côté compositeur, empêchant le grab de se poser — plus aucun
  clic extérieur ne fermait le popup. Corrigé avec une activation
  explicite (léger délai de 30ms) dans `openAnimated()`.

- **`implicitWidth`/`implicitHeight` sont read-only sur `Column`/`Row`** :
  contrairement à un `Item` générique, ces types les calculent
  automatiquement à partir de leurs enfants et refusent toute
  assignation (`Invalid property assignment`). `NotificationsTab.qml`
  et `WallpaperTab.qml` ont donc leur racine en `Item` avec un `Column`
  interne, plutôt qu'un `Column` racine — seul moyen de leur donner une
  taille fixe explicite (nécessaire pour éviter le bug de
  dimensionnement circulaire documenté ci-dessus).

- **Faille d'injection de commande (SSID Wi-Fi)** : `connectTo()` et
  `forgetNetwork()` interpolaient (ancienne version) le SSID directement dans une chaîne
  `sh -c`. Un point d'accès malveillant à portée pouvait diffuser un
  SSID contenant des métacaractères shell (ex: `"; touch /tmp/x; echo "`)
  pour exécuter du code arbitraire dès l'ouverture du panel Wi-Fi ou un
  clic sur "oublier". Le SSID passe désormais par D-Bus
  (`Quickshell.Networking`) ou en argument de `scripts/wifi.sh`, jamais
  dans le texte d'une commande shell.
- **`cliphist delete` ne fonctionnait pas** : la commande attend la
  ligne complète (`"<id>\t<preview>"`) sur son entrée standard, pas
  l'ID seul en argument (message d'erreur "please provide a delete
  query" sinon). Corrigé pour écrire la ligne complète via
  `Process.write()` sur stdin — au passage, ça élimine aussi tout
  risque d'injection puisque rien n'est interpolé dans une commande
  shell.

- **Chemins de fond d'écran passés en shell** : `setWallpaper()`
  interpolait le chemin de l'image (choisi via `zenity`, généralement
  sûr mais sans raison de garder l'exposition) dans une commande
  `sh -c`. Corrigé pour appeler `awww` directement en liste
  d'arguments. `listFolder()` utilisait `find` avec un groupement
  `\( -iname ... -o ... \)` nécessitant un shell ; remplacé par
  `find -iregex` en un seul argument, testé pour produire les mêmes
  résultats (insensible à la casse, tous les formats d'image).
- **Audit complet de tous les appels `sh -c` du projet** : chaque
  commande interpolant une donnée externe a été vérifiée. Seuls le
  SSID Wi-Fi et les chemins de fond d'écran présentaient un risque
  réel (tous deux corrigés ci-dessus) ; le reste (chemins système,
  PID numériques) est sûr par nature ou par construction.

## Module de mises à jour — garde-fous

Le lancement d'une mise à jour (`UpdatesX.qml` → `scripts/launch-update.sh` → `scripts/update-session.sh`) est conçu pour qu'une
mise à jour ne puisse pas être interrompue ou doublée :

- **Terminal détaché de Quickshell** (scope `systemd-run --user`, sinon `setsid`) : un plantage/rechargement du shell
  (fréquent quand Qt, mesa ou hyprland sont remplacés) ne tue plus pacman en pleine transaction.
- **Verrou unique** (`$XDG_RUNTIME_DIR/lumishell-update.lock`) : impossible de lancer deux opérations en même temps, même avec
  un terminal qui rend la main immédiatement (konsole, ghostty, kitty single-instance). L'interface suit ce verrou, pas le
  process du terminal, et le retrouve si Quickshell est relancé pendant une mise à jour.
- **Fenêtre fermée en pleine transaction** (`scripts/pty-keep.py`) : pacman tourne dans un pseudo-terminal tenu par ce relais
  et termine son travail ; aux questions restantes, la réponse est « non ».
- **`systemd-inhibit`** (veille + extinction bloquées pendant l'opération).
- **Contrôles avant lancement** : `db.lck` (jamais supprimé automatiquement), batterie < 40 % sur secteur absent, moins de
  2 Gio libres sur `/` ou `/var`, moins de 100 Mo sur un `/boot` séparé, `CheckSpace` désactivé.
- **Paquets système** (`PkgManager.isCore`) : le menu ne propose pas de les désinstaller.
- **Orphelins** (`scripts/remove-orphans.sh`) : liste affichée, confirmation (défaut : non), `-Rs` et non `-Rns`. Même
  verrou et mêmes contrôles qu'une installation.
- **Installer un paquet** (`scripts/install-package.sh`) : si des mises à jour sont en attente, elles sont installées avec lui
  (`-Syu`), pour ne pas mélanger les versions. Si la base est trop ancienne (404), la mise à jour complète est proposée.
- **Miroirs à jour, puis mise à jour** (bouton du menu, visible si `cachyos-rate-mirrors` est installé) :
  `sudo cachyos-rate-mirrors && sudo pacman -Syyu`. Si le classement des miroirs échoue, la mise à jour n'est pas lancée.
- Pas de rafraîchissement automatique pendant une mise à jour ; notifications seulement après une vérification sans erreur.

### Téléchargement en arrière-plan & progression (façon GNOME Logiciels / Discover / pamac)

- **Taille à télécharger** connue avant de lancer : `pacman -Sup --print-format '%s %f'` sur la base de
  `checkupdates` (`~/.cache/lumishell/checkup-db` ; section `##dl` de `check-updates.sh` ; les paquets déjà en cache sont décomptés).
- **Pré-téléchargement** (`scripts/prefetch-updates.sh`) : `fakeroot pacman -Swu` dans `~/.cache/lumishell/pkg`, **sans root
  et sans rien installer**, basse priorité (`nice` + `ionice`). Jamais sur connexion limitée (NetworkManager `Metered`),
  pendant un jeu (GameMode) ou sur batterie < 50 %. Pause / reprise depuis le menu ; réglage « Télécharger automatiquement »
  (`updatesAutoDownload` dans `store.json`). Au lancement de la vraie mise à jour, `update-session.sh` copie ces paquets dans
  `/var/cache/pacman/pkg` (pacman revérifie leurs signatures). Le cache est nettoyé à chaque vérification.
  Les paquets AUR (compilés) et Flatpak ne sont pas pré-téléchargés.
- **Progression en direct** de l'installation dans la barre et le menu (`scripts/update-probe.sh`, lit `/var/log/pacman.log`
  depuis le lancement) : paquet n / total, dernier paquet, finalisation (hooks).
- **Vérification intelligente** : nouvel essai 2 → 5 → 15 min après une erreur réseau, revérification au retour du réseau
  et au réveil de veille.
- **Fréquence** : toutes les heures, et à l'ouverture du menu si la dernière vérification a plus de 10 min (clic milieu
  sur la tuile = vérifier maintenant).
- **Fin d'opération** : `update-session.sh` écrit le résultat dans `$XDG_RUNTIME_DIR/lumishell-update.result` et rend le
  verrou avant d'attendre Entrée ; la barre notifie « terminée » ou « non terminée ».
- **Cause d'un échec** (`scripts/update-why.py`) : reconnue dans la sortie du terminal (fichiers déjà présents, compilation,
  signature, téléchargement…) et affichée dans le menu. La copie de cette sortie est effacée à la fermeture du terminal.
- **Mise à jour complète** (`scripts/update-all.sh`) : Flatpak est mis à jour même si les dépôts ou l'AUR échouent.
- **Fusion des `.pacnew`** (`scripts/merge-pacnew.sh`) : copie tes versions dans `/var/lib/lumishell/pacnew/<date>`, puis
  fusion automatique à trois versions (`diff3`, original repris des anciens paquets en cache) avec aperçu et confirmation.
  `pacdiff` ne sert que pour le reste : conflits, original absent du cache, fichiers sensibles (comptes, PAM, fstab). Remet la config de pacman si un dépôt a disparu ou n'a plus de miroir.
- **News Arch** : signalées 7 jours, ou jusqu'à « Marquer comme lu » (`newsReadUntil` dans `store.json`).
- **Notification cliquable** : un clic ouvre le menu des mises à jour. IPC : `qs -p ~/.config/quickshell/bar ipc call updates open|check|count`.

### Mise à jour du shell (`services/ShellUpdate.qml`, `scripts/shell-update.sh`)

- Le dépôt git est vérifié toutes les heures (clé SSH, sinon https). « Mettre à jour automatiquement »
  (`shellAutoUpdate` dans `store.json`) installe les nouveautés puis relance la barre, hors jeu, plein écran,
  menu ouvert, verrouillage ou mise à jour du système.
- **Avance rapide seulement** : rien n'est fait si tu as des commits non envoyés, ou si un fichier modifié ici l'est aussi
  dans la mise à jour. Une version qui ne démarre pas est annulée et n'est plus réessayée automatiquement.
- Nouveaux paquets ou nouveaux fichiers à lier : la notification demande de relancer `./download.sh`.
- IPC : `qs -p ~/.config/quickshell/bar ipc call updates shell` (vérifie, renvoie le dernier état connu).

## Version de secours

**Un module, un menu ou une fenêtre cassé** ne fait tomber que lui (`services/Parts.qml`) : il est remplacé par sa dernière
version qui marchait, sinon par une icône d'alerte, et une notification donne le fichier et la ligne. Tout nouveau module se
déclare donc par son nom dans `Components.ModuleRow`, et son menu avec `Services.Parts.panel("NomPanel")`.

**Le cœur** (services, composants partagés, `main/Main.qml`) est différent : en QML, une erreur dans un seul service empêche tous les autres fichiers de charger. `shell.qml` ne dépend donc de rien : si
`main/Main.qml` ne charge pas, il prend la dernière version qui a tourné 20 s (`~/.local/state/lumishell/shell-ok`, écrite
par `scripts/save-good.sh`) et une notification donne le fichier et la ligne en cause. Corriger le fichier suffit : la barre se recharge.
État : `qs -p ~/.config/quickshell/bar ipc call shell state` (`ok`, `partiel`, `secours`, `panne`), et `… shell error`.

## Performances (GPU / CPU)

- La fenêtre de la barre ne fait que **48 px de haut**. Le popup partagé et l'info-bulle vivent dans une surface séparée
  (`lumishell-popup`, `shell.qml`) **mappée uniquement quand elle affiche quelque chose**. Avant, la barre couvrait tout
  l'écran : chaque changement (horloge, CPU…) redessinait et refloutait une surface plein écran.
- **Aucune animation infinie dans la barre** : texte défilant (`Marquee`) et pastille de confidentialité
  s'animent quelques fois puis se figent (survol = relance du défilement). Une appli qui garde le micro ouvert
  en permanence faisait redessiner la barre 60 fois/s.
- Rotations des menus en `RotationAnimator` (thread de rendu). Au repos : ~1 image toutes les 2 s, ~0 % CPU.
- Mesure : `QSG_RENDER_TIMING=1 qs -p ~/.config/quickshell/bar` puis compter les lignes `frame rendered`.

## Points d'attention connus

- **Fond d'écran par écran** : `WallpaperTab` permet de choisir l'écran
  cible (ou tous), le mode d'affichage (`crop`/`fit`/`no` via `awww
  --resize`), statique ou diaporama — tout est persisté dans
  `~/.config/lumishell/store.json`.
- **Popups jamais hors écran** : `components/SharedPopup.qml` borne
  sa position et sa taille à l'écran de la barre ; si la place manque en
  hauteur, son contenu devient automatiquement scrollable (Flickable +
  ScrollBar) plutôt que d'être tronqué.
- **Fermeture au clic extérieur** : `HyprlandFocusGrab` dans
  `components/SharedPopup.qml` — un clic n'importe où en
  dehors du popup le ferme, y compris sur une autre application, pas
  seulement dans Quickshell.
- **Wallpaper enrichi** : bouton "Choisir image" pour sélectionner
  directement un fichier hors du dossier surveillé, choix du type de
  transition (croissance/balayage/cercle/fondu/gauche/droite), favoris
  (étoile sur chaque miniature + filtre), et bouton 🔀 pour un
  changement aléatoire immédiat indépendant du diaporama automatique.
- **Règles automatiques batterie** : `services/BatteryRules.qml` permet
  de changer de profil énergétique ou d'envoyer une notification au
  branchement, au débranchement, ou quand le niveau passe sous un seuil
  en %. Gérable depuis le panel Battery. Un seuil ne se déclenche qu'au
  franchissement vers le bas, pas en continu ; rien ne se déclenche au
  lancement du shell.
- **Wi-Fi fonctionnel** : demande le mot de passe pour les réseaux
  sécurisés inconnus (dépliage inline), réutilise les identifiants
  sauvegardés pour les réseaux déjà connus (D-Bus, `Quickshell.Networking`),
  affiche les erreurs de connexion, permet de déconnecter ou d'oublier
  un réseau, liste scrollable.
- **Réseau par câble USB** (`scripts/usb-net.sh`) : téléphone en partage de connexion, clé 4G vue comme une carte réseau ou
  adaptateur Ethernet. NetworkManager s'y connecte seul et le préfère au Wi-Fi ; le menu réseau montre l'appareil, son
  débit et un bouton Connecter / Déconnecter. iPhone : `usbmuxd` est nécessaire, et il faut accepter « Se fier ».
- **Wi-Fi particuliers** (`scripts/wifi.sh`) : réseaux d'entreprise
  802.1X / eduroam (PEAP, TTLS, certificat client, vérification du
  serveur), réseaux masqués, WEP. Les mots de passe passent par stdin,
  jamais en argument ; un essai raté ne laisse aucun profil. Un réseau
  connu a ses **Options** : connexion auto, adresse MAC, connexion
  limitée, DNS. Un bandeau ouvre la page des portails captifs.
- **Sélecteur de périphérique audio** : les cartes Volume/Micro du
  module Son se déplient pour choisir la sortie/entrée par défaut parmi
  tous les périphériques Pipewire détectés (API native, pas de `pactl`).
- **Module central refondu** : grande carte horloge pleine largeur,
  météo enrichie (humidité, vent, courbe des prochaines heures via
  `Services.Weather.hourly`), calendrier navigable (mois précédent/
  suivant, retour à aujourd'hui).
- **Écran de verrouillage assorti** : `hyprlock.conf` charge
  `~/.config/lumishell/hyprlock-colors.conf`, réécrit par
  `scripts/apply-system-theme.sh` à chaque changement de thème.
- **Presse-papiers** : `ClipboardModule` + service `Clipboard.qml`
  pilotent `cliphist` (copier/supprimer/tout effacer). Nécessite que
  `wl-paste --watch cliphist store` tourne en arrière-plan.
- **Débit réseau temps réel** : le panel WiFi affiche ↓/↑ en Ko/s ou
  Mo/s, calculé depuis `/proc/net/dev` sur
  l'interface de la route par défaut (pas forcément le WiFi — couvre
  aussi l'ethernet).
- **Ne pas déranger** : bandeau dans l'onglet Notifications avec
  minuteur (30 min / 1 h / indéfini). Les notifications continuent
  d'arriver et de s'historiser ; seul le toast flottant est masqué.
  Indicateur discret sur la pill de l'horloge quand actif.
- **Un seul GPU surveillé** : `SystemStats.qml` détecte tous les GPU
  présents via `lspci` au démarrage, puis ne fait tourner qu'UNE seule
  boucle de polling (Nvidia dGPU en priorité, puis AMD dGPU, puis Intel
  iGPU) — jamais les deux en parallèle, pour ne pas gaspiller de cycles
  sur du hardware inactif (typiquement l'iGPU quand la dGPU fait le
  rendu réel).
- **Nvidia + PopupWindow** : si vous rencontrez un gel total à
  l'ouverture d'un popup, vérifiez `explicit_sync = 0` dans la section
  `decoration` de Hyprland (bug connu du driver).
- **Locale nmcli** : `scripts/wifi.sh` force `LC_ALL=C.UTF-8` pour une
  lecture fiable des sorties de `nmcli`.
- **Texte brut partout** : `ui/Text.qml` n'interprète pas le HTML (un
  `<img>` reçu dans une notification chargerait une image distante). Un
  texte mis en forme déclare lui-même `Text.StyledText`.
- **Codes 2FA** : une notification contenant un code reste en mémoire,
  jamais dans `store.json` ; elle disparaît au redémarrage du shell. Le
  bouton « copier » marque le code comme sensible : `cliphist` l'ignore.
- **`store.json` invalide** (modifié à la main) : copié dans
  `store.json.invalide` avant d'être réécrit, avec une notification.
- Après une mise à jour de Qt, recompiler le paquet quickshell
  (sinon crashs possibles, signalés au démarrage dans le log).
