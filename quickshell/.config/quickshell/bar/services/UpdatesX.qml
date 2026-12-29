pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Mises à jour du système, détectées automatiquement :
//   - dépôts officiels : checkupdates (pacman-contrib, base de sync
//     temporaire → ne touche pas /var/lib/pacman), repli sur pacman -Qu
//   - AUR : paru -Qua ou yay -Qua selon celui installé (CachyOS : paru)
//   - Flatpak : flatpak remote-ls --updates
//   - Bazzite (Distro.ostree) : image système et couches rpm-ostree à la place des
//     dépôts, Homebrew à la place de l'AUR (scripts/pkg-ostree.sh)
//   - infos utiles avant de mettre à jour : dernières news Arch, redémarrage
//     requis (noyau changé), fichiers .pacnew, paquets orphelins, dernière MAJ
// Vérification : scripts/check-updates.sh (sources en parallèle, erreurs réseau
// distinguées de "rien à mettre à jour").
// Le lancement de la mise à jour vit ici (et pas dans le popup) et passe par
// scripts/launch-update.sh : le terminal est DÉTACHÉ de Quickshell (scope systemd /
// setsid) et protégé par un verrou + inhibiteur veille/extinction, pour qu'un crash
// ou un rechargement du shell ne puisse pas interrompre pacman en pleine transaction.
//
// Inspiré des gestionnaires de mises à jour "modernes" (GNOME Logiciels, KDE
// Discover, pamac, Windows Update) :
//   - taille à télécharger connue avant de lancer (pacman -Sup sur la base
//     temporaire de checkupdates)
//   - PRÉ-TÉLÉCHARGEMENT en arrière-plan des paquets des dépôts, sans root et
//     sans rien installer (scripts/prefetch-updates.sh) : l'installation
//     devient quasi immédiate. Jamais sur connexion limitée, pendant un jeu
//     ou sur batterie faible ; basse priorité CPU/disque ; annulable.
//   - progression EN DIRECT de l'installation dans la barre (lue dans
//     /var/log/pacman.log : paquet n / total, phase, dernier paquet)
//   - vérification intelligente : nouvelle tentative rapide après une erreur
//     réseau (2 → 5 → 15 min), revérification au retour du réseau et au
//     réveil de veille
//   - notification cliquable : ouvre directement le menu des mises à jour

Singleton {
    id: root

    property int count: 0                 // total toutes sources
    property var packages: []             // [{name, oldVer, newVer, source}] source: repo|aur|flatpak|brew
    property int repoCount: 0
    property int aurCount: 0
    property int flatpakCount: 0
    property int brewCount: 0             // Bazzite

    property string helper: ""            // "paru" | "yay" | "" (pacman seul)
    property bool hasCheckupdates: true
    property bool hasFlatpak: false
    property bool hasBrew: false          // Bazzite
    property string pendingVersion: ""   // Bazzite : version qui démarrera ensuite
    property bool rebootNeeded: false
    property int pacnewCount: 0
    property int orphanCount: 0
    property var lastUpdate: null         // Date | null
    property var news: []                 // [{title, link, date, recent}]
    // annonce de moins de 7 jours pas encore marquée comme lue
    readonly property bool hasRecentNews: news.some(n => n.recent && n.date.getTime() > Store.newsReadUntil)
    function markNewsRead() {
        Store.newsReadUntil = root.news.reduce((m, n) => n.date ? Math.max(m, n.date.getTime()) : m, Store.newsReadUntil);
    }
    // Qt change sans que quickshell soit recompilé : la barre peut planter
    readonly property bool qtMismatch: packages.some(p => p.name === "qt6-base") && !packages.some(p => /^quickshell/.test(p.name))
    property bool lastOpFailed: false     // dernière opération annulée ou en erreur
    property string lastOpTitle: ""
    property bool hasPacdiff: false
    property bool repoError: false        // checkupdates a échoué (réseau, miroir…)
    property string brokenRepos: ""       // dépôts sans miroir : config pacman cassée, pas une panne réseau
    property string repoErrorKind: ""     // "" | "net" | "sig:<dépôt>" (voir check-updates.sh)
    readonly property string repoErrorText: repoErrorKind.startsWith("sig:") ? "Miroir désynchronisé : " + repoErrorKind.slice(4)
                                          : Distro.ostree ? "Image système : vérification impossible"
                                          : repoErrorKind === "net" ? "Dépôts injoignables"
                                          : "Échec de la vérification des dépôts"
    property bool aurError: false
    property bool flatpakError: false
    property bool brewError: false
    readonly property bool hasError: repoError || aurError || flatpakError || brewError

    property bool checking: false
    property var lastChecked: null
    property bool updateRunning: false
    property bool _seenBusy: false        // le verrou de mise à jour a été vu occupé
    property double _startedAt: 0
    property int _lastGoodCount: -1       // dernier total issu d'une vérification sans erreur

    readonly property string helperLabel: Distro.ostree ? "rpm-ostree" : helper.length > 0 ? helper : "pacman"

    // ---------- téléchargement (dépôts) ----------
    property bool hasFakeroot: true
    property real dlTotalBytes: 0         // taille totale des paquets de la mise à jour
    property real dlRemainingBytes: 0     // part qui n'est pas encore en cache
    property int dlFiles: 0
    readonly property bool readyToInstall: repoCount > 0 && dlFiles > 0 && dlRemainingBytes <= 0 && !prefetching
    property bool prefetching: false
    property real prefetchDoneBytes: 0
    property real prefetchSpeed: 0        // octets/s, lissé
    property real _prefetchBase: -1       // taille du cache au démarrage du téléchargement
    property real _prefetchTarget: 0
    property double _prefetchLastT: 0
    property real _prefetchLastB: 0
    readonly property real prefetchProgress: _prefetchTarget > 0 ? Math.min(1, prefetchDoneBytes / _prefetchTarget) : 0
    // "" | "metered" | "game" | "battery" | "error" | "off" | "held" : pourquoi rien ne se télécharge
    // (held = mis en pause par l'utilisateur, jusqu'à "Reprendre" ou de nouvelles MAJ)
    property string prefetchPaused: ""
    readonly property bool autoDownload: Store.updatesAutoDownload
    readonly property string prefetchDir: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/lumishell/pkg"

    // ---------- installation en cours ----------
    property int installDone: 0
    property int installTotal: 0
    property string installLast: ""
    property string installPhase: ""      // "" (prépare/télécharge) | sync | install | hooks | done | failed
    property real _logOffset: -1
    readonly property real installProgress: installTotal > 0 ? Math.min(1, installDone / installTotal) : 0

    signal openRequested()                // la barre ouvre le menu (clic sur la notification)

    function fmtBytes(b) {
        if (b >= 1073741824) return (b / 1073741824).toFixed(2).replace(".", ",") + " Go";
        if (b >= 1048576) return (b / 1048576).toFixed(b >= 104857600 ? 0 : 1).replace(".", ",") + " Mo";
        return Math.max(1, Math.round(b / 1024)) + " Ko";
    }

    Timer {
        interval: 60 * 60 * 1000      // + à l'ouverture du menu (refreshIfStale)
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    function refreshIfStale() {
        if (!root.lastChecked || Date.now() - root.lastChecked.getTime() > 10 * 60000) root.refresh();
    }
    function refresh() {
        if (proc.running || root.updateRunning || root.prefetching) return;
        retryTimer.stop();
        root.checking = true;
        proc.running = true;
    }

    // --- vérification intelligente ---
    // Erreur (réseau, miroir) : nouvelle tentative 2 → 5 → 15 min au lieu
    // d'attendre 1 h avec un compteur faux.
    property int _retryStep: 0
    Timer {
        id: retryTimer
        interval: [2, 5, 15][Math.min(root._retryStep, 2)] * 60 * 1000
        onTriggered: { root._retryStep++; root.refresh(); }
    }
    // Retour du réseau : revérifie (si la dernière vérif date ou a échoué).
    Connections {
        target: Network
        function onActiveInterfaceChanged() {
            if (Network.activeInterface.length > 0) netBack.restart();
        }
    }
    Timer {
        id: netBack
        interval: 8000
        onTriggered: if (root.hasError || !root.lastChecked || Date.now() - root.lastChecked.getTime() > 10 * 60000) root.refresh()
    }
    // Réveil de veille : les minuteries Qt ne "rattrapent" pas le temps
    // passé en veille ; un saut d'horloge > 3 min = on sort de veille.
    property double _lastTick: Date.now()
    Timer {
        interval: 60000; running: true; repeat: true
        onTriggered: {
            const now = Date.now();
            if (now - root._lastTick > 180000) netBack.restart();
            root._lastTick = now;
        }
    }
    // Fin d'un jeu / branchement du chargeur : reprend un téléchargement en attente.
    Connections {
        target: GameMode
        function onGameRunningChanged() { if (!GameMode.gameRunning) Qt.callLater(root.maybePrefetch); }
    }
    Connections {
        target: BatteryX
        function onPluggedChanged() { Qt.callLater(root.maybePrefetch); }
    }
    onAutoDownloadChanged: if (autoDownload) Qt.callLater(root.maybePrefetch); else if (prefetchPaused === "") prefetchPaused = "off"

    // ---------- vérification ----------
    Process {
        id: proc
        command: ["sh", Quickshell.shellDir + "/scripts/check-updates.sh"]
        stdout: StdioCollector {
            onStreamFinished: root._parse(this.text)
        }
        onExited: { root.checking = false; Qt.callLater(root.maybePrefetch); }
    }

    // paquets pour lesquels on veut lire les news / redémarrer
    function isCritical(name) {
        if (Distro.ostree && /^(bazzite|bluefin|aurora)/.test(name)) return 1;   // l'image elle-même
        return /^(linux|nvidia|mesa|systemd|glibc|hyprland|quickshell|pacman|grub|mkinitcpio)/.test(name) ? 1 : 0;
    }

    function _unescape(s) {
        return s.replace(/&amp;/g, "&").replace(/&lt;/g, "<").replace(/&gt;/g, ">")
                .replace(/&quot;/g, "\"").replace(/&#0?39;/g, "'");
    }

    function _parse(text) {
        const sections = { info: [], repo: [], aur: [], flatpak: [], brew: [], news: [], dl: [] };
        let cur = null;
        for (const raw of text.split("\n")) {
            const line = raw.replace(/\r$/, "");
            const m = line.match(/^##(\w+)$/);
            if (m) { cur = sections[m[1]] || null; continue; }
            if (cur && line.trim().length > 0) cur.push(line);
        }

        // --- info ---
        const info = {};
        for (const l of sections.info) {
            const i = l.indexOf("=");
            if (i > 0) info[l.slice(0, i)] = l.slice(i + 1).trim();
        }
        root.helper = info.helper || "";
        root.hasCheckupdates = info.checkupdates !== "0";
        root.hasFlatpak = info.flatpak === "1";
        root.hasBrew = info.brew === "1";
        root.pendingVersion = info.pending || "";
        root.hasPacdiff = info.pacdiff === "1";
        root.hasFakeroot = info.fakeroot !== "0";
        root.repoError = (info.rc_repo || "0") !== "0";
        root.brokenRepos = info.norepo || "";
        root.repoErrorKind = info.repo_err || "";
        root.aurError = (info.rc_aur || "0") !== "0";
        root.flatpakError = (info.rc_flatpak || "0") !== "0";
        root.brewError = (info.rc_brew || "0") !== "0";
        const prevReboot = root.rebootNeeded;
        root.rebootNeeded = info.reboot === "1";
        root.pacnewCount = parseInt(info.pacnew) || 0;
        root.orphanCount = parseInt(info.orphans) || 0;
        if (info.last) {
            // 2026-09-30T08:00:00+0200 -> +02:00
            const d = new Date(info.last.replace(/([+-]\d\d)(\d\d)$/, "$1:$2"));
            root.lastUpdate = isNaN(d.getTime()) ? null : d;
        }

        // --- paquets ---
        const parsePkg = (l, source) => {
            const p = l.trim().split(/\s+/);
            if (p.length >= 4 && p[2] === "->") return { name: p[0], oldVer: p[1], newVer: p[3], source };
            return { name: p[0], oldVer: "", newVer: p[1] || "", source };
        };
        const repo = sections.repo.map(l => parsePkg(l, "repo"));
        const aur = sections.aur.map(l => parsePkg(l, "aur"));
        // flatpak : "app.id<TAB>version"
        const flat = sections.flatpak.map(l => {
            const p = l.split("\t");
            return { name: p[0].trim(), oldVer: "", newVer: (p[1] || "").trim(), source: "flatpak" };
        });
        // brew : nom, ancienne, nouvelle, "cask" ou rien
        const brew = sections.brew.map(l => {
            const p = l.split("\t");
            return { name: p[0], oldVer: p[1] || "", newVer: p[2] || "", source: "brew", installation: p[3] || "" };
        });
        // tri : paquets sensibles d'abord, puis alphabétique
        const cmp = (x, y) => (root.isCritical(y.name) - root.isCritical(x.name)) || x.name.localeCompare(y.name);
        repo.sort(cmp); aur.sort(cmp); flat.sort(cmp); brew.sort(cmp);
        const hadChecked = root.lastChecked !== null;
        root.repoCount = repo.length;
        root.aurCount = aur.length;
        root.flatpakCount = flat.length;
        root.brewCount = brew.length;
        root.packages = repo.concat(aur, flat, brew);
        root.count = root.packages.length;

        // --- news Arch ---
        const now = Date.now();
        const news = [];
        for (const item of sections.news) {
            const t = item.match(/<title>(.*?)<\/title>/);
            const lk = item.match(/<link>(.*?)<\/link>/);
            const dt = item.match(/<pubDate>(.*?)<\/pubDate>/);
            if (!t) continue;
            const d = dt ? new Date(dt[1]) : null;
            const ok = d && !isNaN(d.getTime());
            news.push({
                title: root._unescape(t[1].replace(/<!\[CDATA\[|\]\]>/g, "").trim()),
                link: lk ? lk[1].trim() : "https://archlinux.org/news/",
                date: ok ? d : null,
                // une version de Bazzite par semaine : une info, pas une alerte
                recent: ok && !Distro.ostree && (now - d.getTime()) < 7 * 86400 * 1000
            });
        }
        const prevNews = root.hasRecentNews;
        if (news.length > 0) root.news = news;   // hors ligne : garde les annonces connues

        // --- taille à télécharger ---
        let tot = 0, rem = 0, nf = 0;
        for (const l of sections.dl) {
            const p = l.split("\t");
            const sz = parseFloat(p[0]) || 0;
            tot += sz; nf++;
            if (p[1] !== "1") rem += sz;
        }
        root.dlTotalBytes = tot;
        root.dlRemainingBytes = rem;
        root.dlFiles = nf;
        root.lastChecked = new Date();

        // Notifications : seulement quand ça augmente par rapport à la dernière vérification
        // SANS erreur (sinon une panne réseau passagère déclenche de fausses alertes).
        const baseline = root._lastGoodCount;
        if (!root.hasError) root._lastGoodCount = root.count;
        if (root.hasError) retryTimer.restart(); else root._retryStep = 0;
        if (!root.hasError && baseline >= 0 && root.count > baseline) root._userHold = false;   // nouvelles MAJ : la pause tombe
        if (!root.hasError && baseline >= 0 && root.count > baseline)
            root._notifyAction((root.count - baseline) + " nouvelle(s) mise(s) à jour",
                root.count + " en attente" + (root.dlTotalBytes > 0 ? " · " + root.fmtBytes(root.dlTotalBytes) : "")
                + (root.autoDownload && root.dlRemainingBytes > 0 ? " — téléchargement en arrière-plan" : "")
                + "\nCliquer pour ouvrir");
        else if (hadChecked && root.hasRecentNews && !prevNews)
            Quickshell.execDetached(["notify-send", "-a", "Mises à jour", "-u", "critical",
                "News Arch à lire", root.news[0].title]);
        if (hadChecked && root.rebootNeeded && !prevReboot)
            Quickshell.execDetached(["notify-send", "-a", "Mises à jour", "-u", "critical",
                "Redémarrage requis", Distro.ostree ? "Une nouvelle version du système est prête." : "Le noyau a été mis à jour."]);
    }

    // Notification avec action par défaut : un clic dessus ouvre le menu
    // (notify-send --wait renvoie la clé de l'action invoquée).
    // Une seule notification "vivante" : la précédente (toujours en attente
    // d'un clic) est terminée avant d'envoyer la nouvelle.
    property var _pendingNotif: null
    function _notifyAction(title, body) {
        root._pendingNotif = ["notify-send", "-a", "Mises à jour", "-i", "software-update-available",
                              "-A", "default=Ouvrir", "--wait", title, body];
        if (notifProc.running) notifProc.running = false;   // onExited enverra la nouvelle
        else root._sendPendingNotif();
    }
    function _sendPendingNotif() {
        if (!root._pendingNotif) return;
        notifProc.command = root._pendingNotif;
        root._pendingNotif = null;
        notifProc.running = true;
    }
    Process {
        id: notifProc
        stdout: StdioCollector {
            onStreamFinished: if (this.text.trim() === "default") root.openRequested()
        }
        onExited: Qt.callLater(root._sendPendingNotif)
    }

    // ---------- pré-téléchargement ----------
    property bool _userHold: false
    function _prefetchBlocker(force) {
        if (!root.hasCheckupdates || !root.hasFakeroot) return "error";
        if (force) return "";
        if (root._userHold) return "held";
        if (!root.autoDownload) return "off";
        if (GameMode.gameRunning) return "game";
        if (BatteryX.hasBattery && !BatteryX.plugged && BatteryX.percentage < 50) return "battery";
        return "";
    }
    function maybePrefetch() { root.prefetchNow(false); }
    function prefetchNow(force) {
        if (root.prefetching || root.updateRunning || proc.running) return;
        if (root.repoError || root.repoCount === 0 || root.dlRemainingBytes <= 0) { root.prefetchPaused = ""; return; }
        const why = root._prefetchBlocker(force);
        root.prefetchPaused = why;
        if (why !== "") return;
        if (force) root._userHold = false;
        root.prefetching = true;
        root.prefetchDoneBytes = 0;
        root.prefetchSpeed = 0;
        root._prefetchBase = -1;
        root._prefetchTarget = root.dlRemainingBytes;
        prefetchProc.command = ["sh", Quickshell.shellDir + "/scripts/prefetch-updates.sh"].concat(force ? ["force"] : []);
        prefetchProc.running = true;
        sizeProc.running = true;      // mesure de référence (taille du cache avant)
        prefetchPoll.start();
    }
    // hold = pause voulue par l'utilisateur (pas de reprise automatique)
    function cancelPrefetch(hold) {
        if (hold) root._userHold = true;
        if (!root.prefetching) return;
        // pacman (sous fakeroot/nice) est un petit-enfant : on le vise par son
        // dossier de cache, unique à ce shell. Il garde les .part pour reprendre.
        Quickshell.execDetached(["pkill", "-TERM", "-f", "--", "--cachedir " + root.prefetchDir]);
        root._prefetchCancelled = true;
    }
    property bool _prefetchCancelled: false

    Process {
        id: prefetchProc
        onExited: (code, status) => {
            prefetchPoll.stop();
            root.prefetching = false;
            root.prefetchSpeed = 0;
            if (root._prefetchCancelled) { root._prefetchCancelled = false; root.prefetchPaused = root._userHold ? "held" : ""; root._recount(); return; }
            if (code === 0) { root.dlRemainingBytes = 0; root.prefetchPaused = ""; }
            else if (code === 10) root.prefetchPaused = "metered";
            else if (code === 11) root.prefetchPaused = "";
            else { root.prefetchPaused = "error"; root._recount(); }
        }
    }
    // Progression : taille du dossier de cache (fichiers .part compris).
    Timer {
        id: prefetchPoll
        interval: 1000; repeat: true
        onTriggered: if (!sizeProc.running) sizeProc.running = true
    }
    Process {
        id: sizeProc
        command: ["sh", "-c", "mkdir -p \"$1\"; du -sb \"$1\" | cut -f1", "sh", root.prefetchDir]
        stdout: StdioCollector {
            onStreamFinished: {
                const b = parseFloat(this.text) || 0;
                const now = Date.now();
                if (root._prefetchBase < 0) { root._prefetchBase = b; root._prefetchLastB = b; root._prefetchLastT = now; return; }
                root.prefetchDoneBytes = Math.max(0, b - root._prefetchBase);
                const dt = (now - root._prefetchLastT) / 1000;
                if (dt > 0.3) {
                    const v = Math.max(0, (b - root._prefetchLastB) / dt);
                    root.prefetchSpeed = root.prefetchSpeed > 0 ? root.prefetchSpeed * 0.6 + v * 0.4 : v;
                    root._prefetchLastB = b; root._prefetchLastT = now;
                }
            }
        }
    }
    // Après une annulation / un échec : nouvelle vérification, qui recalcule
    // aussi ce qui reste à télécharger (paquets déjà en cache exclus).
    function _recount() { if (!proc.running && !root.updateRunning) { root.checking = true; proc.running = true; } }

    // ---------- lancement de la mise à jour ----------
    // kind : "all" (dépôts + AUR + flatpak) | "repo" (pacman seul) | "aur" | "flatpak" | "brew"
    function commandFor(kind) {
        if (Distro.ostree) return "sh " + root._q(Quickshell.shellDir + "/scripts/pkg-ostree.sh") + " update " + kind;
        const pac = "sudo pacman -Syu";
        const full = root.helper.length > 0 ? root.helper + " -Syu" : pac;
        const flat = "flatpak update";
        if (kind === "repo") return pac;
        if (kind === "aur") return root.helper.length > 0 ? root.helper + " -Sua" : pac;
        if (kind === "flatpak") return flat;
        return root.hasFlatpak ? full + " && " + flat : full;
    }

    function _labelFor(kind) {
        return kind === "repo" ? (Distro.ostree ? "système" : "dépôts") : kind === "brew" ? "Homebrew" : kind === "aur" ? "AUR" : kind === "flatpak" ? "Flatpak" : "complète";
    }

    function _q(s) { return "'" + s.replace(/'/g, "'\\''") + "'"; }

    // Point d'entrée unique : refuse tout lancement si une opération est déjà en cours.
    property string opTitle: ""           // titre de l'opération en cours (terminal)
    property string opMode: ""            // upgrade | install | light
    function _begin(title, cmd, mode) {
        if (root.updateRunning) return;
        root.opTitle = title;
        root.opMode = mode;
        root.updateRunning = true;
        root._seenBusy = false;
        root._startedAt = Date.now();
        root.lastOpFailed = false;
        root.cancelPrefetch(false);   // la vraie mise à jour reprend la main sur les paquets
        root.installDone = 0;
        root.installLast = "";
        root.installPhase = "";
        root.installTotal = mode === "upgrade" && !Distro.ostree ? root.repoCount + root.aurCount : 0;
        root._logOffset = -1;
        if (!probe.running) probe.running = true;   // relève tout de suite la taille du journal
        launchProc.command = ["sh", Quickshell.shellDir + "/scripts/launch-update.sh", title, cmd, mode];
        launchProc.running = true;
        watchTimer.restart();
    }

    function runUpdate(kind) { _begin("Mise à jour " + root._labelFor(kind), root.commandFor(kind), "upgrade"); }
    function runPacdiff() { _begin("Fusion des .pacnew", "bash " + root._q(Quickshell.shellDir + "/scripts/merge-pacnew.sh"), "light"); }
    // installation / désinstallation d'un paquet (services/PkgSearch.qml, PkgManager.qml)
    function runInstall(name, cmd) { _begin("Installation de " + name, cmd, "install"); }
    function runPkgOp(title, cmd) { _begin(title, cmd, "install"); }
    function removeOrphans() { _begin("Paquets orphelins", "sh " + root._q(Quickshell.shellDir + "/scripts/remove-orphans.sh"), "install"); }

    // rc : code de sortie, ou -1 si inconnu (terminal jamais démarré, fermé…)
    function _finish(rc) {
        watchTimer.stop();
        root.lastOpTitle = root.opTitle || "Opération";
        root.lastOpFailed = rc > 0;
        if (rc > 0)
            Quickshell.execDetached(["notify-send", "-a", "Mises à jour", "-i", "dialog-warning",
                root.lastOpTitle + " : non terminée", "Annulée ou en erreur : le détail est dans le terminal."]);
        else if (rc === 0 && root.opMode === "upgrade")
            Quickshell.execDetached(["notify-send", "-a", "Mises à jour", "-i", "software-update-available",
                root.lastOpTitle + " : terminée", root.installDone > 0 ? root.installDone + " paquet(s) installé(s)" : Distro.ostree ? "Le système, lui, change au prochain démarrage" : "Rien à installer"]);
        root.updateRunning = false;
        root.installTotal = 0;
        root._logOffset = -1;
        root.refresh();
    }

    // Lance le terminal. Certains terminaux (konsole, ghostty, kitty en mode single-instance…)
    // rendent la main tout de suite : on ne se fie donc PAS à la fin de ce process, mais au
    // verrou tenu par update-session.sh (voir watchTimer).
    Process {
        id: launchProc
        onExited: (code, status) => { if (code === 127) root._finish(-1); }   // aucun terminal trouvé
    }

    // Le verrou est tenu par update-session.sh (et hérité par pacman) tant que ça
    // tourne. La même sonde lit la progression dans /var/log/pacman.log.
    Process {
        id: probe
        command: ["sh", Quickshell.shellDir + "/scripts/update-probe.sh", String(root._logOffset)]
        stdout: StdioCollector {
            onStreamFinished: {
                const o = {};
                for (const l of this.text.trim().split("\n")) {
                    const i = l.indexOf("=");
                    if (i > 0) o[l.slice(0, i)] = l.slice(i + 1).trim();
                }
                const busy = o.lock === "busy";
                if (root._logOffset < 0) root._logOffset = parseFloat(o.size) || 0;
                else if (o.done !== undefined) {
                    root.installDone = parseInt(o.done) || 0;
                    root.installLast = o.last || "";
                    root.installPhase = o.phase || "";
                    if (root.installDone > root.installTotal) root.installTotal = root.installDone;
                }
                if (root._resume) {            // sonde de démarrage
                    root._resume = false;
                    if (busy) {
                        root.updateRunning = true;
                        root._seenBusy = true;
                        root._startedAt = Date.now();
                        watchTimer.restart();
                    }
                    return;
                }
                if (busy) { root._seenBusy = true; return; }
                // résultat écrit depuis le lancement : fini, même si le terminal reste ouvert
                if (o.rc !== undefined && parseFloat(o.end) * 1000 >= root._startedAt - 1000) {
                    root._finish(parseInt(o.rc));
                    return;
                }
                // libre : fini si on l'a vu occupé, ou si le terminal n'a jamais démarré (délai 30 s)
                if (root._seenBusy || (!launchProc.running && Date.now() - root._startedAt > 30000))
                    root._finish(-1);
            }
        }
    }

    Timer {
        id: watchTimer
        interval: 2000
        repeat: true
        onTriggered: if (!probe.running) probe.running = true
    }

    // Quickshell relancé pendant une mise à jour : la retrouver au lieu de croire que tout est libre.
    property bool _resume: false
    Component.onCompleted: { root._resume = true; root._logOffset = -1; probe.running = true; }
}
