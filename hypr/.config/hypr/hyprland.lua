-- Configuration Hyprland (Lua). Référence : https://wiki.hypr.land/Configuring/Start/
-- Vérifier avant de recharger : Hyprland --verify-config -c ~/.config/hypr/hyprland.lua


------------------
---- MONITORS ----
------------------

-- See https://wiki.hypr.land/Configuring/Basics/Monitors/

-- Détection de la machine, une seule fois par chargement et sans lancer de
-- processus : seulement des lectures dans /sys et /proc. Pour un réglage propre
-- à un PC : ~/.config/hypr/local.lua (chargé à la fin, hors du dépôt).
-- LUMIC_RACINE : autre racine que /, pour simuler une machine.
local ROOT = os.getenv("LUMIC_RACINE") or ""
local function readFile(path, format)
    local f = io.open(ROOT .. path, "rb")
    if not f then return nil end
    local ok, v = pcall(f.read, f, format or "l")
    f:close()
    return ok and v or nil
end
local function fileExists(path)
    local f = io.open(ROOT .. path, "rb")
    if f then f:close() end
    return f ~= nil
end

-- Cartes graphiques : { ["0x10de"] = true, ... } et celle qui affiche au démarrage
local GPUS, BOOT_GPU = {}, nil
for i = 0, 9 do
    local dir = "/sys/class/drm/card" .. i .. "/device/"
    local vendor = readFile(dir .. "vendor")
    if vendor then
        GPUS[vendor] = true
        if readFile(dir .. "boot_vga") == "1" then BOOT_GPU = vendor end
    end
end

-- Portable : type de châssis, sinon présence d'une batterie de PC
local IS_LAPTOP = (function()
    local laptop = { ["8"]=true, ["9"]=true, ["10"]=true, ["11"]=true, ["14"]=true, ["30"]=true, ["31"]=true, ["32"]=true }
    if laptop[readFile("/sys/class/dmi/id/chassis_type") or ""] then return true end
    for _, name in ipairs({ "BAT0", "BAT1", "BAT2", "BATT", "CMB0" }) do
        if readFile("/sys/class/power_supply/" .. name .. "/type") == "Battery" then return true end
    end
    return false
end)()

-- Parcourt les ports où un écran est branché : fn("DP-1", dossier, vendeur)
local PORTS = {}
for _, kind in ipairs({ "eDP", "LVDS", "DSI", "DP", "HDMI-A", "DVI-D", "DVI-I" }) do
    for n = 1, 8 do PORTS[#PORTS + 1] = kind .. "-" .. n end
end
local function eachPort(fn)
    for card = 0, 9 do
        local vendor = readFile("/sys/class/drm/card" .. card .. "/device/vendor")
        if vendor then
            for _, port in ipairs(PORTS) do
                local dir = "/sys/class/drm/card" .. card .. "-" .. port .. "/"
                if readFile(dir .. "status") == "connected" then
                    local r = fn(port, dir, vendor)
                    if r then return r end
                end
            end
        end
    end
end
-- Carte qui affiche le bureau : celle de l'écran interne, sinon celle où des
-- écrans sont branchés. boot_vga ne sert qu'à départager : sur un portable
-- hybride récent il peut désigner la carte NVIDIA, et sur un PC fixe la puce
-- intégrée alors que les écrans sont sur la carte dédiée.
local DISPLAY_GPU = (function()
    local internal, first, boot
    eachPort(function(port, _, vendor)
        if port:find("^eDP") or port:find("^LVDS") or port:find("^DSI") then internal = internal or vendor end
        if vendor == BOOT_GPU then boot = vendor end
        first = first or vendor
    end)
    return (IS_LAPTOP and internal) or boot or first or BOOT_GPU
end)()
local NVIDIA_MAIN = fileExists("/proc/driver/nvidia/version")
    and (DISPLAY_GPU == nil or DISPLAY_GPU == "0x10de")

-- Port d'un écran, d'après son nom de modèle ; nil s'il n'est pas branché
local function findScreen(model)
    return eachPort(function(port, dir)
        local edid = readFile(dir .. "edid", "a")
        return edid and edid:find(model, 1, true) and port
    end)
end

-- Écrans du bureau de Lumi, reconnus par leur modèle quel que soit le port.
-- "desc:" marche aussi pour un écran allumé après le démarrage.
local GAME_SCREEN      = "desc:Acer Technologies XB253Q"      -- 240 Hz, principal
local WIDE_SCREEN      = "desc:Acer Technologies Acer X34A"   -- ultrawide
local GAME_SCREEN_PORT = findScreen("XB253Q")

-- Fallback pour tout écran non explicitement listé ci-dessous :
-- résolution et fréquence préférées par l'écran, échelle automatique.
hl.monitor({
    output   = "",
    mode     = "preferred",
    position = "auto",
    scale    = "auto",
})

-- Si un écran fantôme "Unknown-1" apparaît (bug noyau connu, cf FAQ
-- Hyprland), décommenter :
-- hl.monitor({ output = "Unknown-1", disabled = true })

-- VRR : géré globalement par misc.vrr (plein écran seulement), cf MISC.
-- Acer XB253Q (240Hz), écran principal / jeu.
-- Note : le panel remonte "vrrCapable: yes" (vérifié avec hyprctl
-- monitors, 0.57.2) ; si ça repasse à "no", activer Adaptive-Sync /
-- FreeSync dans le menu OSD de l'écran.
hl.monitor({
    output   = GAME_SCREEN,
    mode     = "1920x1080@239.76",
    position = "0x0",
    scale    = "1",
})
-- Acer X34A (ultrawide 3440x1440@60, VRR capable), à droite.
hl.monitor({
    output   = WIDE_SCREEN,
    mode     = "3440x1440@59.97",
    position = "1920x0",
    scale    = "1",
})

-- Écran interne d'un portable. Dalle 1920x1080 : bridée à 40fps (demandé).
-- Toute autre dalle garde sa définition, avec une échelle automatique.
-- "auto" : en 0x0 s'il est seul, sinon à droite des écrans ci-dessus, sans
-- les recouvrir (Hyprland replace tout à chaque branchement).
if IS_LAPTOP then
    eachPort(function(port, dir)
        if not port:find("^eDP") then return end
        local fullHd = readFile(dir .. "modes") == "1920x1080"
        hl.monitor({
            output   = port,
            mode     = fullHd and "1920x1080@40" or "preferred",
            position = "auto",
            scale    = fullHd and "1" or "auto",
        })
    end)
end

---------------------
---- MY PROGRAMS ----
---------------------

-- Set programs that you use
local terminal    = "kitty --start-as=normal -o remember_window_size=no" -- force fenêtre normale (jamais plein écran/maximisé au lancement)
local fileManager = "dolphin"
-- Menu d'applications : launcher natif LumiShell (Quickshell), plus de
-- dépendance à rofi. Voir IpcHandler "launcher" dans shell.qml.
local menu        = "qs -p \"$HOME/.config/quickshell/bar\" ipc call launcher toggle"


-------------------
---- AUTOSTART ----
-------------------

-- See https://wiki.hypr.land/Configuring/Basics/Autostart/

-- Autostart necessary processes (like notifications daemons, status bars, etc.)
-- Or execute your favorite apps at launch like this:
--
hl.on("hyprland.start", function ()
   hl.exec_cmd("dbus-update-activation-environment --systemd --all")
   hl.exec_cmd("gnome-keyring-daemon --start --components=secrets")
   hl.exec_cmd("awww-daemon")
   -- QSG_RENDER_LOOP=basic : démarrage de la bar ~36 s -> ~13 s de CPU (NVIDIA, mesuré 10/12).
   hl.exec_cmd("QSG_RENDER_LOOP=basic qs -p \"$HOME/.config/quickshell/bar\"")

   hl.exec_cmd("wl-paste --type text --watch cliphist store")
   hl.exec_cmd("wl-paste --type image --watch cliphist store")
   -- Sous Wayland, le contenu copié appartient à l'appli source : il
   -- disparaît quand on la ferme. wl-clip-persist en garde une copie.
   -- "regular" seulement : sur la sélection primaire (clic milieu) il
   -- casse la sélection à la souris dans certaines applis.
   hl.exec_cmd("wl-clip-persist --clipboard regular")
   hl.exec_cmd("systemctl --user start hyprpolkitagent")
   -- Veille auto : ~/.config/hypr/hypridle.conf. Relancé s'il s'arrête (sans
   -- lui, plus de verrou automatique) ; la boucle finit avec Hyprland.
   hl.exec_cmd("while hyprctl version >/dev/null 2>&1; do hypridle; sleep 2; done")

   -- Écran principal des applis X11 (jeux Proton) = le 240Hz. Sans ça,
   -- un jeu plein écran peut s'ouvrir à la résolution de l'ultrawide
   -- (FAQ Hyprland "Fullscreen applications open with secondary
   -- monitor's resolution").
   if GAME_SCREEN_PORT then
      hl.exec_cmd("xrandr --output " .. GAME_SCREEN_PORT .. " --primary")
   end
end)


-------------------------------
---- ENVIRONMENT VARIABLES ----
-------------------------------

-- See https://wiki.hypr.land/Configuring/Advanced-and-Cool/Environment-variables/

hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")

-- Driver VA-API (décodage vidéo : navigateurs, Parsec...) : celui de la carte
-- qui affiche, et seulement s'il est installé. Un mauvais choix ici coupe le
-- décodage partout ; dans le doute, libva choisit seul (AMD, nouveau, VM,
-- vieux Intel en i965).
local function hasVaapi(name) return fileExists("/usr/lib/dri/" .. name .. "_drv_video.so") end
if NVIDIA_MAIN then
    if hasVaapi("nvidia") then
        hl.env("LIBVA_DRIVER_NAME", "nvidia") -- nvidia-vaapi-driver (paquet AUR/repo "libva-nvidia-driver")
        hl.env("NVD_BACKEND", "direct")       -- requis par nvidia-vaapi-driver pour le pont VA-API -> NVDEC/NVENC
    end
    hl.env("__GLX_VENDOR_LIBRARY_NAME", "nvidia") -- recommandé par le wiki Hyprland (NVIDIA)
elseif DISPLAY_GPU == "0x8086" and hasVaapi("iHD") and not hasVaapi("i965") then
    hl.env("LIBVA_DRIVER_NAME", "iHD") -- intel-media-driver
end
hl.env("QT_QPA_PLATFORMTHEME", "qt5ct")
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "auto") -- Discord/VSCode/... en Wayland natif (plus net, moins de lag que XWayland)


-----------------------
----- PERMISSIONS -----
-----------------------

-- See https://wiki.hypr.land/Configuring/Advanced-and-Cool/Permissions/
-- Please note permission changes here require a Hyprland restart and are not applied on-the-fly
-- for security reasons

-- hl.config({
--   ecosystem = {
--     enforce_permissions = true,
--   },
-- })

-- hl.permission("/usr/(bin|local/bin)/grim", "screencopy", "allow")
-- hl.permission("/usr/(lib|libexec|lib64)/xdg-desktop-portal-hyprland", "screencopy", "allow")
-- hl.permission("/usr/(bin|local/bin)/hyprpm", "plugin", "allow")


-----------------------
---- LOOK AND FEEL ----
-----------------------

-- Refer to https://wiki.hypr.land/Configuring/Basics/Variables/
hl.config({
    general = {
        -- Bord des fenêtres aligné sur les îlots de la barre (marge de 6),
        -- et même écart de 6 entre deux fenêtres (gaps_in compte double).
        gaps_in  = 3,
        gaps_out = 6,

        border_size = 2,

        col = {
            active_border   = { colors = {"rgba(7C3AEDee)"} },
            inactive_border = "rgba(595959aa)",
        },

        -- Set to true to enable resizing windows by clicking and dragging on borders and gaps
        resize_on_border = true,

        -- Tearing activé : sur un moniteur VRR+240Hz, le laisser à false
        -- empêche TOUT direct scanout même pour les apps qui le
        -- demandent explicitement (jeux plein écran type CS2) -> force
        -- le compositeur à toujours repasser par une passe de composition
        -- complète, ce qui ajoute de la latence et de la charge GPU pour
        -- rien sur ces apps précises. true ne force PAS le tearing
        -- partout : Hyprland ne l'utilise qu'en plein écran, si la fenêtre
        -- le demande ou si une règle "immediate" la vise (cf WINDOW RULES)
        -- -> le bureau/animations restent inchangés.
        -- Tearing utile seulement sur PC fixe (écran 240Hz, jeux type
        -- CS2) : moins de latence en plein écran. Inutile sur laptop
        -- (écran 40fps, pas de gain, désactivé par simplicité/stabilité).
        allow_tearing = not IS_LAPTOP,

        layout = "dwindle",

        -- Fenêtres flottantes aimantées aux bords d'écran et entre elles.
        snap = {
            enabled      = true,
            window_gap   = 10,
            monitor_gap  = 10,
            respect_gaps = true,
        },
    },

    decoration = {
        rounding       = 15,
        rounding_power = 6,

        -- Change transparency of focused and unfocused windows
        active_opacity   = 1.0,
        inactive_opacity = 1.0, -- 1.0 : plus de flou derrière chaque fenêtre inactive (gain GPU)

        shadow = {
            -- Seulement sous les fenêtres flottantes (règle no-shadow-tiled) :
            -- elles se détachent du fond, sans coût pour les autres.
            enabled      = true,
            range        = 24,
            render_power = 3,
            color        = 0x66000000,
        },

        blur = {
            enabled   = true,
            size      = 3,
            passes    = 1,
            vibrancy  = 0.1696,
            -- Menus contextuels (clic droit) floutés eux aussi, cohérent
            -- avec le verre de LumiShell. Les pixels quasi transparents
            -- (alpha < 0.2) ne sont pas floutés.
            popups    = true,
        },
    },

    animations = {
        enabled = true,
    },

})

-- Section "render" absente jusqu'ici -> ces deux réglages ne changent
-- rien visuellement, ils évitent juste du travail GPU inutile :
--   - direct_scanout : permet au compositeur de sauter la composition
--     et d'envoyer directement le buffer d'une fenêtre plein écran au
--     display quand rien d'autre ne se superpose (jeux, vidéo plein
--     écran) -> moins de charge GPU/latence sur ces cas précis, aucun
--     effet sur le bureau normal avec plusieurs fenêtres visibles.
--   - expand_undersized_textures : évite un upscale répété à chaque
--     frame pour les fenêtres plus petites que leur texture déclarée,
--     petit gain GPU en continu.
hl.config({
    render = {
        -- direct_scanout désactivé partout : sur NVIDIA il provoquait
        -- des écrans noirs aléatoires en plein écran (jeux Proton/XWayland
        -- dont le format de buffer n'est pas scanout-compatible), et des
        -- flickers sur iGPU Intel/Mesa côté laptop. Gain de latence négligeable.
        direct_scanout = false,
        expand_undersized_textures = true,
    },
})

-- cursor.no_break_fs_vrr (PC fixe uniquement) : évite
-- que le simple mouvement de la souris force un nouveau framerate en
-- plein écran VRR, ce qui cause des micro-spikes. "2" = auto (actif
-- seulement en contenu "game"), donc aucun effet sur le bureau normal
-- ni sur le laptop (pas de VRR). Purement fonctionnel, rien de visuel.
if not IS_LAPTOP then
    hl.config({ cursor = { no_break_fs_vrr = 2 } })
end
-- Le curseur démarre sur l'écran principal 240Hz.
if GAME_SCREEN_PORT then
    hl.config({ cursor = { default_monitor = GAME_SCREEN_PORT } })
end
if NVIDIA_MAIN then
    hl.config({
        -- NVIDIA : la gestion des couleurs et l'anti-flicker causaient des
        -- retards de présentation de 100 ms à 5 s (mesuré 10/12 avec
        -- QSG_RENDER_TIMING=1). Ne pas réactiver sans re-mesurer.
        render = {
            cm_enabled = false,
        },
        opengl = {
            nvidia_anti_flicker = false,
        },
    })
else
    -- Intel, AMD : nouveau scheduler de rendu, pensé pour améliorer les
    -- FPS sur les machines peu puissantes.
    hl.config({
        render = {
            new_render_scheduling = true,
        },
    })
end

-- Curseur jamais caché automatiquement.
-- hide_on_key_press désactivé : en jeu, maintenir une touche (ex : D)
-- cache le curseur, puis chaque clic le réaffiche. Ce va-et-vient
-- casse le verrouillage de la souris dans le jeu, et le curseur
-- s'échappe vers l'autre écran (DP-1 / DP-3 côte à côte).
hl.config({
    cursor = {
        hide_on_key_press = false,
        -- inactive_timeout désactivé (0) pour la même raison : en jeu le
        -- pointeur verrouillé ne "bouge" pas pour Hyprland, donc après 5 s
        -- à spammer ZQSD/Ctrl il se cachait, et le clic suivant le
        -- réaffichait -> le jeu perdait le grab de la souris.
        inactive_timeout  = 0,
        -- Super+virgule (focus écran suivant) : le curseur suit sur la
        -- dernière fenêtre de l'autre écran, sinon follow_mouse renverrait
        -- le focus au premier mouvement de souris.
        warp_on_monitor_change = 1,
    },
})

-- Scratchpad "magic" refermé automatiquement quand on change de bureau.
hl.config({
    binds = {
        hide_special_on_workspace_change = true,
    },
})

----------------------------------
---- BLUR — LumiShell (calques) ----
----------------------------------
-- no_anim : QML gère déjà sa propre transition d'ouverture/fermeture ;
-- une animation Hyprland du calque en plus se superposerait.
-- (Les anciennes règles "lumibar" et "quickshell.*" ont été retirées :
-- plus aucun calque n'utilise ces namespaces.)
-- Verre léger de LumiShell : la barre, ses tuiles et ses menus (popups
-- inclus, ils vivent dans la même fenêtre) ont un fond légèrement
-- translucide ; ce flou du calque fournit l'effet "liquid glass".
-- ignore_alpha 0.3 : le vide transparent entre les tuiles n'est jamais
-- flouté, seules les surfaces réelles le sont.
-- Lanceur et presse-papiers : leur voile sombre couvre tout l'écran, donc
-- le bureau entier passe en flou derrière eux, le temps qu'ils sont ouverts.
-- Pour un verre plus ou moins marqué : Theme.glassBg / Theme.glassTile
-- (services/Theme.qml) ; 1 = opaque, 0.6 = très vitreux.
hl.layer_rule({
    name    = "lumishell-glass",
    match   = { namespace = "^lumishell-(bar|popup|osd|slider-osd|launcher|clipboard)$" },
    blur    = true,
    ignore_alpha = 0.3,
    no_anim = true,
})

-- Preset: fluide + léger rebond sur les fenêtres (style macOS), reste discret/rapide pour rester léger.
-- Voir https://wiki.hypr.land/Configuring/Advanced-and-Cool/Animations/
hl.curve("easeOutQuint", { type = "bezier", points = { {0.23, 1}, {0.32, 1} } }) -- transition nette, bordures/layers
hl.curve("quick",        { type = "bezier", points = { {0.25, 0.1}, {0.25, 1} } }) -- fade/workspaces rapides

-- Spring resserré pour un rebond net qui se stabilise vite (moins de
-- frames d'interpolation calculées en continu, ressenti plus "snappy").
hl.curve("softBounce", { type = "spring", mass = 0.8, stiffness = 90, damping = 14 }) -- "damping" (nom officiel, cf FAQ ; "dampening" n'est qu'un alias toléré)

hl.animation({ leaf = "global",        enabled = true,  speed = 12,   bezier = "default" })
hl.animation({ leaf = "border",        enabled = true,  speed = 8,    bezier = "easeOutQuint" })

-- Fenêtres : rebond plus court et plus rapide à s'installer.
hl.animation({ leaf = "windows",       enabled = true,  speed = 4,    spring = "softBounce" })
hl.animation({ leaf = "windowsIn",     enabled = true,  speed = 4,    spring = "softBounce", style = "popin 80%" })
hl.animation({ leaf = "windowsOut",    enabled = true,  speed = 3,    bezier = "quick",      style = "popin 80%" })

-- Fades et layers : rapides, pas de rebond, pour rester perçu comme instantané.
hl.animation({ leaf = "fadeIn",        enabled = true,  speed = 6,    bezier = "quick" })
hl.animation({ leaf = "fadeOut",       enabled = true,  speed = 6,    bezier = "quick" })
hl.animation({ leaf = "fade",          enabled = true,  speed = 6,    bezier = "quick" })
hl.animation({ leaf = "layers",        enabled = true,  speed = 7,    bezier = "easeOutQuint" })
hl.animation({ leaf = "layersIn",      enabled = true,  speed = 7,    bezier = "easeOutQuint", style = "fade" })
hl.animation({ leaf = "layersOut",     enabled = true,  speed = 6,    bezier = "quick",        style = "fade" })
hl.animation({ leaf = "fadeLayersIn",  enabled = true,  speed = 6,    bezier = "quick" })
hl.animation({ leaf = "fadeLayersOut", enabled = true,  speed = 6,    bezier = "quick" })

-- Workspaces : léger fade, rapide, sans glissement latéral pour éviter tout effet "lourd".
hl.animation({ leaf = "workspaces",    enabled = true,  speed = 5,    bezier = "quick", style = "fade" })
hl.animation({ leaf = "workspacesIn",  enabled = true,  speed = 5,    bezier = "quick", style = "fade" })
hl.animation({ leaf = "workspacesOut", enabled = true,  speed = 5,    bezier = "quick", style = "fade" })
-- Scratchpad (Super+S) : descend du haut, pour le distinguer d'un vrai bureau.
hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 4, bezier = "easeOutQuint", style = "slidefadevert -20%" })
hl.animation({ leaf = "zoomFactor",    enabled = true,  speed = 10,   bezier = "quick" })

-- Ref https://wiki.hypr.land/Configuring/Basics/Workspace-Rules/
-- "Smart gaps" / "No gaps when only"
-- uncomment all if you wish to use that.
hl.workspace_rule({ workspace = "w[tv1]", gaps_out = 0, gaps_in = 0 })
hl.workspace_rule({ workspace = "f[1]",   gaps_out = 0, gaps_in = 0 })
hl.window_rule({
    name  = "no-gaps-wtv1",
    match = { float = false, workspace = "w[tv1]" },
    border_size = 0,
    rounding    = 0,
})
hl.window_rule({
    name  = "no-gaps-f1",
    match = { float = false, workspace = "f[1]" },
    border_size = 0,
    rounding    = 0,
})

hl.window_rule({
    name  = "no-shadow-tiled",
    match = { float = false },
    no_shadow = true,
})

-- Bureaux libres : n'importe quel bureau peut s'afficher sur n'importe quel écran
-- (Super+N l'amène sur l'écran actif, ou y met le focus s'il est déjà affiché).
-- Seuls les bureaux de démarrage sont fixés :
-- 1 sur le 240Hz (DP-1), 6 sur l'ultrawide (DP-3).
-- Sans effet quand ces écrans ne sont pas branchés.
hl.workspace_rule({ workspace = "1", monitor = GAME_SCREEN, default = true })
hl.workspace_rule({ workspace = "6", monitor = WIDE_SCREEN, default = true })

-- See https://wiki.hypr.land/Configuring/Layouts/Dwindle-Layout/ for more
hl.config({
    dwindle = {
        preserve_split = true, -- You probably want this
    },
})

-- See https://wiki.hypr.land/Configuring/Layouts/Master-Layout/ for more
hl.config({
    master = {
        new_status = "master",
    },
})

-- See https://wiki.hypr.land/Configuring/Layouts/Scrolling-Layout/ for more
hl.config({
    scrolling = {
        fullscreen_on_one_column = true,
    },
})

----------------
----  MISC  ----
----------------

hl.config({
    misc = {
        -- Fond géré par awww : inutile de rendre le fond/logo par défaut.
        force_default_wallpaper  = 0,
        disable_hyprland_logo    = true,
        disable_splash_rendering = true,

        -- VRR seulement pour les jeux en plein écran (content-type "game",
        -- posé par la règle xwayland-fullscreen-content-game plus bas) :
        -- évite le flicker VRR sur le bureau NVIDIA, et les vidéos plein
        -- écran restent à fréquence fixe. 0 sur laptop (pas de VRR).
        -- Si un jeu natif Wayland n'active plus le VRR : repasser à 2.
        vrr = IS_LAPTOP and 0 or 3,

        -- Swallow : une appli graphique lancée depuis kitty remplace le
        -- terminal jusqu'à sa fermeture.
        enable_swallow = true,
        swallow_regex  = "^(kitty)$",

        -- Réveille l'écran (DPMS) au premier mouvement souris/touche
        -- plutôt que d'ignorer l'input tant que l'écran est éteint.
        mouse_move_enables_dpms = true,
        key_press_enables_dpms  = true,

        -- Le verrou LumiShell vit dans Quickshell : si la barre plante ou
        -- est redémarrée pendant que la session est verrouillée, Hyprland
        -- laisse un nouveau verrou reprendre la main (Super+L) au lieu de
        -- rester bloqué sur l'écran rouge "lockdead".
        allow_session_lock_restore = true,
    },
})

-- debug.vfr (ex misc:vfr avant 0.55) : réduit le nombre de frames
-- envoyées au compositeur quand rien ne bouge à l'écran (idle) ->
-- moins de charge GPU/CPU et de conso, sans toucher au rendu visible
-- quand quelque chose bouge réellement (aucune limite de FPS actifs,
-- aucun changement visuel).
hl.config({
    debug = {
        vfr = true,
    },
})


---------------
---- INPUT ----
---------------

hl.config({
    input = {
        kb_layout  = "fr,us",
        kb_variant = "",
        kb_model   = "",
        -- Pas d'option xkb ici : "grp:ctrl_shift_alt_toggle" n'existe pas
        -- (xkb ne connaît que des combinaisons à 2 touches). Le switch
        -- FR <-> US se fait par le raccourci Ctrl+Alt+Shift (KEYBINDINGS).
        kb_options = "",
        kb_rules   = "",

        follow_mouse = 1, -- le focus suit la souris (jeux plein écran : curseur bloqué par confine_pointer, cf WINDOW RULES)

        sensitivity   = 0,      -- -1.0 - 1.0, 0 means no modification.
        accel_profile = "flat", -- pas d'accélération : mouvement 1:1 (visée en jeu)

        numlock_by_default = true,

        -- À la fermeture d'une fenêtre, le focus revient sur la dernière
        -- utilisée (MRU) plutôt que sur la "suivante" du layout.
        focus_on_close = 2,

        touchpad = {
            natural_scroll = false,
        },
    },
})

-- Le profil "flat" ci-dessus est fait pour viser à la souris. Sur un pavé
-- tactile il oblige à de longs gestes : accélération normale pour lui seul.
-- (Pavé du portable ; sans effet sur une machine qui n'a pas ce nom.)
hl.device({
    name          = "elan0709:00-04f3:31bf-touchpad",
    accel_profile = "adaptive",
})

hl.gesture({
    fingers = 3,
    direction = "horizontal",
    action = "workspace"
})

hl.config({
    ecosystem = {
        no_update_news  = true,
        no_donation_nag = true,
    },
})


---------------------
---- KEYBINDINGS ----
---------------------

local mainMod = "SUPER" -- Sets "Windows" key as main modifier

-- Example binds, see https://wiki.hypr.land/Configuring/Basics/Binds/ for more
hl.bind(mainMod .. " + Q", hl.dsp.exec_cmd(terminal))
local closeWindowBind = hl.bind(mainMod .. " + C", hl.dsp.window.close())
-- closeWindowBind:set_enabled(false)
-- Quitter ferme toutes les applis sans enregistrer : il faut appuyer deux
-- fois en 3 s (M est juste à côté de la virgule, "écran suivant").
local quitArmed = false
hl.bind(mainMod .. " + M", function()
    if quitArmed then
        hl.dispatch(hl.dsp.exec_cmd("command -v hyprshutdown >/dev/null 2>&1 && hyprshutdown || hyprctl dispatch 'hl.dsp.exit()'"))
        return
    end
    quitArmed = true
    hl.dispatch(hl.dsp.exec_cmd("notify-send -t 3000 'Quitter Hyprland ?' 'Appuie encore sur Super + M pour fermer la session.'"))
    hl.timer(function() quitArmed = false end, { timeout = 3000, type = "oneshot" })
end)
hl.bind(mainMod .. " + E", hl.dsp.exec_cmd(fileManager))
hl.bind(mainMod .. " + T", hl.dsp.window.float({ action = "toggle" })) -- déplacé, SUPER+V pris par le presse-papiers
-- Presse-papiers natif LumiShell (remplace cliphist | rofi -dmenu).
hl.bind(mainMod .. " + V", hl.dsp.exec_cmd("qs -p \"$HOME/.config/quickshell/bar\" ipc call clipboard toggle"))
hl.bind(mainMod .. " + F", hl.dsp.window.fullscreen({ action = "toggle" }))
hl.bind(mainMod .. " + SHIFT + F", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" })) -- agrandie, la barre reste visible
-- Lanceur d'applications natif LumiShell (apps + calculatrice intégrée).
hl.bind(mainMod .. " + space", hl.dsp.exec_cmd(menu))
-- Profil énergie : cycle performance -> équilibré -> éco -> performance
-- (power-profiles-daemon). Si un profil n'existe pas sur la machine (ex.
-- "performance" absent), repli sur équilibré. La barre (BatteryModule)
-- se met à jour toute seule via D-Bus.
-- Passe par l'IPC Quickshell (API native, instantané) au lieu de powerprofilesctl.
hl.bind(mainMod .. " + P", hl.dsp.exec_cmd("n=$(qs -p \"$HOME/.config/quickshell/bar\" ipc call power cycle) && notify-send -t 1500 'Profil énergie' \"$n\""))
hl.bind(mainMod .. " + SHIFT + P", hl.dsp.window.pseudo()) -- ex Super+P, déplacé
hl.bind(mainMod .. " + J", hl.dsp.layout("togglesplit"))    -- dwindle only
-- Verrouillage LumiShell (mot de passe PAM requis). Shell arrêté ou figé :
-- lock_cmd de hypridle prend le relais (hyprlock). locked = true : si le shell
-- plante écran verrouillé, Super+L repose un verrou au lieu d'être ignoré.
local lockScreen = "pidof -q hyprlock || timeout 2 qs -p \"$HOME/.config/quickshell/bar\" ipc call lock lock || loginctl lock-session"
hl.bind(mainMod .. " + L", hl.dsp.exec_cmd(lockScreen), { locked = true })
-- Capot fermé : verrouille seulement. La mise en veille reste décidée par
-- logind (HandleLidSwitch). Sans effet sur une machine sans capot.
hl.bind("switch:on:Lid Switch", hl.dsp.exec_cmd(lockScreen), { locked = true })

-- Disposition clavier FR <-> US : Ctrl+Alt+Shift, dans n'importe quel
-- ordre (la dernière touche pressée est le "keysym", les deux autres
-- les modificateurs -> 3 binds). Notification avec la disposition active.
local kbSwitch = "hyprctl switchxkblayout all next >/dev/null"
    .. " && notify-send -t 1200 -h string:x-canonical-private-synchronous:kblayout 'Clavier'"
    .. " \"$(hyprctl devices -j | jq -r '([.keyboards[] | select(.main)] + .keyboards)[0].active_keymap')\""
hl.bind("CTRL + ALT + Shift_L",   hl.dsp.exec_cmd(kbSwitch))
hl.bind("CTRL + SHIFT + Alt_L",   hl.dsp.exec_cmd(kbSwitch))
hl.bind("ALT + SHIFT + Control_L", hl.dsp.exec_cmd(kbSwitch))

-- Captures (grim + slurp) : fichier ET presse-papiers, puis notification.
-- Même dossier et même format de nom que le bouton du menu Contrôle.
-- Rien n'est écrit ni copié si la sélection est annulée ou si grim échoue.
local function screenshot(selection, grimArgs)
    return hl.dsp.exec_cmd(selection
        .. 'f="$HOME/Pictures/Screenshots/$(date +%F_%H-%M-%S).png"; mkdir -p "${f%/*}"; '
        .. "grim " .. grimArgs .. ' "$f" && wl-copy --type image/png < "$f" '
        .. '&& notify-send -t 2500 -i "$f" "Capture enregistrée" "${f##*/}"')
end
hl.bind("Print",               screenshot('g=$(slurp) || exit 0; ', '-g "$g"')) -- zone
hl.bind(mainMod .. " + Print", screenshot("", ""))                              -- tous les écrans
hl.bind(mainMod .. " + SHIFT + Print", screenshot(                              -- fenêtre active
    [[g=$(hyprctl activewindow -j | jq -er '"\(.at[0]),\(.at[1]) \(.size[0])x\(.size[1])"') || exit 0; ]], '-g "$g"'))

-- Loupe autour du curseur (utilise l'animation zoomFactor définie plus haut).
-- Super+= : zoom x2, puis retour normal au second appui. Pas de Super+- :
-- en AZERTY c'est la touche du 6, donc aussi le raccourci du bureau 6.
local zoomed = false
hl.bind(mainMod .. " + equal", function()
    zoomed = not zoomed
    hl.config({ cursor = { zoom_factor = zoomed and 2 or 1 } }) -- "hyprctl keyword" n'existe plus en config Lua
end)

-- Move focus with mainMod + arrow keys
hl.bind(mainMod .. " + left",  hl.dsp.focus({ direction = "left" }))
hl.bind(mainMod .. " + right", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + up",    hl.dsp.focus({ direction = "up" }))
hl.bind(mainMod .. " + down",  hl.dsp.focus({ direction = "down" }))

-- Déplacer (Shift) ou redimensionner (Ctrl) la fenêtre active au clavier
for key, d in pairs({ left = { -40, 0 }, right = { 40, 0 }, up = { 0, -40 }, down = { 0, 40 } }) do
    hl.bind(mainMod .. " + SHIFT + " .. key, hl.dsp.window.move({ direction = key }))
    hl.bind(mainMod .. " + CTRL + " .. key,  hl.dsp.window.resize({ x = d[1], y = d[2], relative = true }), { repeating = true })
end

-- Retour au bureau précédent
hl.bind(mainMod .. " + Tab", hl.dsp.focus({ workspace = "previous" }))

-- Switch workspaces avec mainMod + touches physiques 1-9
-- (code:10 = touche physique "1", code:11 = "2", ... code:18 = "9")
-- On utilise code: plutot que le symbole, car en layout FR ces touches
-- produisent é " ' ( - è _ ç à et non 1 2 3 ... -> le bind sur "1" ne matchait rien.
for i = 1, 9 do
    hl.bind(mainMod .. " + code:" .. (i + 9), function()
        -- Déjà affiché sur un écran -> on y déplace juste le focus.
        -- Sinon -> on l'amène sur l'écran actif.
        local ws = hl.get_workspace(i)
        if ws and ws.visible then
            hl.dispatch(hl.dsp.focus({ workspace = i }))
        else
            hl.dispatch(hl.dsp.focus({ workspace = i, on_current_monitor = true }))
        end
    end)
    hl.bind(mainMod .. " + SHIFT + code:" .. (i + 9),     hl.dsp.window.move({ workspace = i }))
end

-- Écran suivant : focus / déplacer la fenêtre active
hl.bind(mainMod .. " + comma",         hl.dsp.focus({ monitor = "+1" }))
hl.bind(mainMod .. " + SHIFT + comma", hl.dsp.window.move({ monitor = "+1" }))

-- Example special workspace (scratchpad)
hl.bind(mainMod .. " + S",         hl.dsp.workspace.toggle_special("magic"))
hl.bind(mainMod .. " + SHIFT + S", hl.dsp.window.move({ workspace = "special:magic" }))

-- Move/resize windows with mainMod + LMB/RMB and dragging
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Laptop multimedia keys for volume and LCD brightness
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),      { locked = true, repeating = true })
-- Mute : pas de "repeating", sinon touche maintenue = bascule en boucle.
hl.bind("XF86AudioMute",        hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),     { locked = true })
hl.bind("XF86AudioMicMute",     hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),   { locked = true })
hl.bind("XF86MonBrightnessUp",  hl.dsp.exec_cmd("brightnessctl -c backlight -e4 -n2 set 5%+ && qs -p \"$HOME/.config/quickshell/bar\" ipc call brightness refresh"),                  { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown",hl.dsp.exec_cmd("brightnessctl -c backlight -e4 -n2 set 5%- && qs -p \"$HOME/.config/quickshell/bar\" ipc call brightness refresh"),                  { locked = true, repeating = true })

-- Touches média via l'IPC Quickshell (MPRIS natif, même lecteur que le
-- widget média de la barre) : plus de dépendance à playerctl.
local media = "qs -p \"$HOME/.config/quickshell/bar\" ipc call media "
hl.bind("XF86AudioNext",  hl.dsp.exec_cmd(media .. "next"),        { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd(media .. "playPause"),   { locked = true })
hl.bind("XF86AudioPlay",  hl.dsp.exec_cmd(media .. "playPause"),   { locked = true })
hl.bind("XF86AudioStop",  hl.dsp.exec_cmd("playerctl stop"),       { locked = true }) -- pas d'équivalent IPC (optionnel)
hl.bind("XF86AudioPrev",  hl.dsp.exec_cmd(media .. "previous"),    { locked = true })
-- Secours si le clavier n'envoie pas les touches média
hl.bind(mainMod .. " + F10", hl.dsp.exec_cmd(media .. "previous"),  { locked = true })
hl.bind(mainMod .. " + F11", hl.dsp.exec_cmd(media .. "playPause"), { locked = true })
hl.bind(mainMod .. " + F12", hl.dsp.exec_cmd(media .. "next"),      { locked = true })


--------------------------------
---- WINDOWS AND WORKSPACES ----
--------------------------------

-- See https://wiki.hypr.land/Configuring/Basics/Window-Rules/
-- and https://wiki.hypr.land/Configuring/Basics/Workspace-Rules/

-- Example window rules that are useful

-- Ne pas ajouter la règle d'exemple suppress_event = "maximize" : elle rend
-- inerte le bouton maximiser des applis et le double-clic sur leur titre.

-- Force le tearing direct sur les fenêtres plein écran (jeux) : allow_tearing
-- dans general n'est qu'une autorisation globale, il faut aussi que la
-- fenêtre elle-même soit marquée pour l'utiliser. Jeux seulement (XWayland,
-- et CS2 en Wayland natif) : une vidéo dans Firefox ou mpv se déchirerait.
hl.window_rule({
    name  = "gaming-tearing",
    match = { xwayland = true, fullscreen = true },

    immediate = true,
})
hl.window_rule({
    name  = "cs2-tearing",
    match = { initial_title = "^Counter-Strike 2$", fullscreen = true },

    immediate = true,
})

-- content=game (PC fixe) pour activer réellement cursor.no_break_fs_vrr
-- ="auto" : les jeux natifs comme wine/proton n'annoncent quasi jamais
-- le content-type Wayland "game" eux-mêmes. "content" est une règle
-- statique (évaluée une seule fois à l'ouverture, sur initialClass) :
-- la combiner avec match={fullscreen=true} (dynamique) ne fonctionne
-- pas de façon fiable. On cible donc les fenêtres XWayland qui
-- s'annoncent déjà plein écran dès leur création (cas typique
-- wine/proton en fullscreen exclusif) plutôt que TOUTE fenêtre
-- XWayland (Discord, Steam UI, etc. resteraient donc non taguées).
-- Purement fonctionnel (VRR/scheduling), aucun changement de rendu.
if not IS_LAPTOP then
    hl.window_rule({
        name    = "xwayland-fullscreen-content-game",
        match   = { xwayland = true, fullscreen = true },
        content = "game",
    })
    -- Jeux Steam/Proton : leur classe est "steam_app_<id>" dès
    -- l'ouverture, même s'ils démarrent en fenêtré puis passent en
    -- plein écran (cas que la règle ci-dessus rate).
    hl.window_rule({
        name    = "steam-games-content-game",
        -- cs2 volontairement EXCLU : content=game active le VRR (misc.vrr=3)
        -- et, combiné au tearing sur NVIDIA, CS2 saccadait (frame pacing
        -- cassé). Le curseur de CS2 reste bloqué via steam-games-confine-pointer.
        match   = { initial_class = "^steam_app_.*" },
        content = "game",
    })
end

-- Souris verrouillée dans le jeu côté Hyprland (FAQ "My mouse cursor
-- keeps escaping the game window!") : même si le jeu perd son propre
-- grab (spam de touches + clics), le curseur ne peut plus partir sur
-- l'autre écran. Règle dynamique : levée dès que le jeu quitte le
-- plein écran.
hl.window_rule({
    name  = "games-confine-pointer",
    match = { content = "game", fullscreen = true },
    confine_pointer = true,
})
hl.window_rule({
    name  = "steam-games-confine-pointer",
    -- cs2 inclus : sa classe n'est pas steam_app_*, et le client Steam
    -- actuel n'applique pas l'option de lancement gamescope
    -- (--force-grab-cursor), donc rien ne retenait le curseur.
    match = { class = "^(steam_app_.*|cs2)$", fullscreen = true },
    confine_pointer = true,
})
-- CS2 en Wayland natif (cs2.sh : SDL_VIDEO_DRIVER=wayland) : un client
-- Wayland ne choisit pas son écran, il s'ouvrait donc sur l'écran
-- focus (souvent DP-3). On le force sur le bureau 1 = DP-1 (240Hz).
-- Match sur le titre initial : la classe Wayland de CS2 est peu fiable.
hl.window_rule({
    name      = "cs2-on-dp1",
    match     = { initial_title = "^Counter-Strike 2$" },
    workspace = "1",
})
hl.window_rule({
    name  = "cs2-title-confine-pointer",
    match = { initial_title = "^Counter-Strike 2$", fullscreen = true },
    confine_pointer = true,
})
-- Tout jeu XWayland plein écran (Minecraft Java : classe
-- "Minecraft* 1.21.1", contentType none -> ratés par les règles
-- ci-dessus). Les applis Wayland natives (Firefox...) ne sont pas
-- concernées. fullscreen_state_internal = 2 : vrai plein écran ; "fullscreen"
-- compte aussi une fenêtre agrandie (Super+Shift+F), où la barre doit
-- rester accessible à la souris.
hl.window_rule({
    name  = "xwayland-fullscreen-confine-pointer",
    match = { xwayland = true, fullscreen_state_internal = 2 },
    confine_pointer = true,
})
hl.window_rule({
    name  = "minecraft-confine-pointer",
    match = { class = "^Minecraft.*", fullscreen = true },
    confine_pointer = true,
})

hl.window_rule({
    -- Fix some dragging issues with XWayland
    name  = "fix-xwayland-drags",
    match = {
        class      = "^$",
        title      = "^$",
        xwayland   = true,
        float      = true,
        fullscreen = false,
        pin        = false,
    },

    no_focus = true,
})

-- Layer rules also return a handle.
-- local overlayLayerRule = hl.layer_rule({
--     name  = "no-anim-overlay",
--     match = { namespace = "^my-overlay$" },
--     no_anim = true,
-- })
-- overlayLayerRule:set_enabled(false)

-- Pas de mise en veille tant qu'une fenêtre est en plein écran (jeu, film).
-- 2 = vrai plein écran : une fenêtre seulement agrandie ne doit pas empêcher
-- le verrouillage automatique.
hl.window_rule({
    name  = "idle-inhibit-fullscreen",
    match = { fullscreen_state_internal = 2 },
    idle_inhibit = "fullscreen",
})

-- Steam : liste d'amis et réglages en flottant.
hl.window_rule({
    name  = "steam-friends",
    match = { class = "^steam$", title = "^Friends List$" },
    float = true,
    size  = "400 700",
})
hl.window_rule({
    name  = "steam-settings",
    match = { class = "^steam$", title = "^Steam Settings$" },
    float = true,
})

-- Picture-in-Picture (Firefox, en anglais ou en français) : flottant, épinglé, coin bas-droit.
hl.window_rule({
    name  = "pip",
    match = { title = "^(Picture-in-Picture|Incrustation vidéo)$" },
    float = true,
    pin   = true,
    keep_aspect_ratio = true,
    size  = "480 270",
    move  = "monitor_w-500 monitor_h-290",
})

-- Petits outils et boîtes de dialogue : flottants et centrés.
hl.window_rule({
    name  = "dialogs-float",
    match = { class = "^(org\\.pulseaudio\\.pavucontrol|pavucontrol|xdg-desktop-portal-gtk|org\\.freedesktop\\.impl\\.portal\\.desktop\\.kde|hyprpolkitagent|org\\.kde\\.polkit-kde-authentication-agent-1)$" },
    float  = true,
    center = true,
})

-- Hyprland-run windowrule
hl.window_rule({
    name  = "move-hyprland-run",
    match = { class = "hyprland-run" },

    move  = "20 monitor_h-120",
    float = true,
})

-- Couleurs des bordures assorties au fond d'écran : fichier généré par
-- LumiShell (scripts/apply-system-theme.sh) à chaque changement de fond.
-- Chargé en dernier pour remplacer les couleurs de general.col ci-dessus ;
-- s'il n'existe pas encore, ces couleurs par défaut restent en place.
do
    local home = os.getenv("HOME")
    if home then
        local path = home .. "/.config/lumishell/hyprland-colors.lua"
        local f = io.open(path, "r")
        if f then
            f:close()
            local ok, err = pcall(dofile, path)
            if not ok then print("lumishell: " .. tostring(err)) end
        end
    end
end

-- Réglages propres à ce PC (écrans, clavier...), hors du dépôt. Une erreur
-- dedans est signalée sans empêcher la session de démarrer.
do
    local path = (os.getenv("HOME") or "") .. "/.config/hypr/local.lua"
    local f = io.open(path, "r")
    if f then
        f:close()
        local ok, err = pcall(dofile, path)
        if not ok then print("local.lua : " .. tostring(err)) end
    end
end
