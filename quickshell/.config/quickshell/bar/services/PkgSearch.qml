pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Recherche / installation de paquets depuis le menu des mises à jour, avec
// l'installeur choisi : pacman (dépôts), paru ou yay (dépôts + AUR), flatpak.
// Bazzite (Distro.ostree) : flatpak, brew, ou rpm-ostree en dernier recours.
// La recherche passe par scripts/search-packages.sh ; l'installation passe par
// UpdatesX (même terminal détaché, même verrou, mêmes garde-fous que les MAJ).

Singleton {
    id: root

    property var installers: Distro.ostree ? ["flatpak"] : ["pacman"]          // ceux présents sur la machine
    readonly property string installer: installers.indexOf(Store.pkgSearchInstaller) >= 0
                                        ? Store.pkgSearchInstaller
                                        : Distro.ostree ? "flatpak"
                                        : (installers.indexOf("paru") >= 0 ? "paru" : installers.indexOf("yay") >= 0 ? "yay" : "pacman")

    property string query: ""
    property var results: []                     // [{source, name, version, installed, remote, desc, popularity, outOfDate}]
    property var errors: []                      // [string]
    property bool searching: false
    property bool truncated: false
    readonly property int maxResults: 80

    function setInstaller(i) {
        if (Store.pkgSearchInstaller === i) return;
        Store.pkgSearchInstaller = i;
        if (root.query.length > 0) Qt.callLater(root._run);
    }

    // appelée à chaque frappe : la recherche part 350 ms après la dernière touche
    function search(q) {
        root.query = q.trim();
        if (root.query.length < 2) {
            debounce.stop();
            if (proc.running) proc.running = false;
            root.results = []; root.errors = []; root.searching = false; root.truncated = false;
            return;
        }
        debounce.restart();
    }

    function install(pkg) {
        const q = UpdatesX._q;
        let cmd;
        if (root.installer === "flatpak") cmd = "flatpak install " + q(pkg.remote || "flathub") + " " + q(pkg.name);
        else if (Distro.ostree) cmd = "sh " + q(Quickshell.shellDir + "/scripts/install-package.sh") + " "
                 + (pkg.remote === "cask" ? "cask" : root.installer) + " " + q(pkg.name);
        else cmd = "sh " + q(Quickshell.shellDir + "/scripts/install-package.sh") + " " + root.installer + " "
                 + q((root.installer !== "pacman" && pkg.remote ? pkg.remote + "/" : "") + pkg.name);
        UpdatesX.runInstall(pkg.name, cmd);
    }

    function pageUrl(pkg) {
        const n = encodeURIComponent(pkg.name);
        return pkg.source === "aur" ? "https://aur.archlinux.org/packages/" + n
             : pkg.source === "flatpak" ? "https://flathub.org/apps/" + n
             : pkg.source === "brew" ? "https://formulae.brew.sh/" + (pkg.remote === "cask" ? "cask/" : "formula/") + n
             : Distro.ostree ? root._rpmUrl(pkg)
             : "https://archlinux.org/packages/?q=" + n;
    }

    // dépôt COPR ("copr:copr.fedorainfracloud.org:compte:projet") ou Fedora
    function _rpmUrl(pkg) {
        const c = (pkg.remote || "").match(/^copr:[^:]+:(?:group_)?([^:]+):([^:]+)$/);
        return c ? "https://copr.fedorainfracloud.org/coprs/" + (/:group_/.test(pkg.remote) ? "g/" : "") + c[1] + "/" + c[2] + "/"
                 : "https://packages.fedoraproject.org/pkgs/" + encodeURIComponent(pkg.name) + "/";
    }

    Timer { id: debounce; interval: 350; onTriggered: root._run() }

    property string _pending: ""
    function _run() {
        if (root.query.length < 2) return;
        root.searching = true;
        if (proc.running) { root._pending = root.query; proc.running = false; return; }   // onExited relance
        proc.command = ["sh", Quickshell.shellDir + "/scripts/search-packages.sh", root.installer].concat(root.query.split(/\s+/));
        proc._for = root.installer + "\n" + root.query;
        proc.running = true;
    }

    // pertinence : nom exact > commence par > contient > description seule ;
    // puis installé, popularité AUR, ordre d'origine (dépôts déjà triés par pacman)
    function _rank(list, q) {
        const words = q.toLowerCase().split(/\s+/).filter(w => w.length > 0);
        const first = words[0] || "";
        const score = p => {
            const n = p.name.toLowerCase();
            const id = p.source === "flatpak" ? n.split(".").pop() : n;
            if (n === q.toLowerCase() || id === first) return 0;
            if (n.startsWith(first) || id.startsWith(first)) return 1;
            if (words.every(w => n.indexOf(w) >= 0)) return 2;
            return 3;
        };
        list.forEach((p, i) => { p._s = score(p); p._i = i; });
        list.sort((a, b) => (a._s - b._s) || (a.source === "repo" ? 0 : 1) - (b.source === "repo" ? 0 : 1)
                            || (b.popularity - a.popularity) || (a._i - b._i));
        return list;
    }

    Process {
        id: proc
        property string _for: ""
        stdout: StdioCollector {
            onStreamFinished: {
                if (proc._for !== root.installer + "\n" + root.query) return;   // réponse périmée
                const res = [], errs = [];
                for (const l of this.text.split("\n")) {
                    if (l.length === 0) continue;
                    const p = l.split("\t");
                    if (p[0] === "#err") { errs.push(p[2] || "erreur"); continue; }
                    if (p.length < 6) continue;
                    res.push({ source: p[0], name: p[1], version: p[2], installed: p[3] === "1", remote: p[4],
                               desc: p[5], popularity: parseFloat(p[6]) || 0, outOfDate: p[7] === "1" });
                }
                const ranked = root._rank(res, root.query);
                root.truncated = ranked.length > root.maxResults;
                root.results = ranked.slice(0, root.maxResults);
                root.errors = errs;
            }
        }
        onExited: {
            if (root._pending.length > 0) { root._pending = ""; Qt.callLater(root._run); return; }
            root.searching = false;
        }
    }

    // installeurs disponibles
    Process {
        running: true
        command: ["sh", "-c", "if [ -e /run/ostree-booted ]; then echo flatpak; { [ -x /home/linuxbrew/.linuxbrew/bin/brew ] || command -v brew >/dev/null 2>&1; } && echo brew; echo rpm-ostree; exit; fi; " +
                  "echo pacman; for c in paru yay flatpak; do command -v $c >/dev/null 2>&1 && echo $c; done"]
        stdout: StdioCollector {
            onStreamFinished: root.installers = this.text.trim().split("\n").filter(s => s.length > 0)
        }
    }

    // après une installation : rafraîchit les pastilles "installé"
    Connections {
        target: UpdatesX
        function onUpdateRunningChanged() { if (!UpdatesX.updateRunning && root.query.length >= 2) root._run(); }
    }
}
