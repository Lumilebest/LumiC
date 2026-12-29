pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Paquets installés (onglet "Installés" du module Mises à jour) :
// liste via scripts/list-installed.sh, désinstallation via UpdatesX (même
// terminal détaché, même verrou, mêmes garde-fous que les mises à jour).
// Garde aussi l'onglet ouvert du menu, pour le retrouver à la réouverture.

Singleton {
    id: root

    property string tab: "updates"          // updates | search | installed

    property var packages: []               // [{source, name, version, size, date, explicit, requiredBy, installation, desc}]
    property bool loading: false
    property var loadedAt: null
    property int explicitCount: 0
    property int depCount: 0
    property int aurCount: 0
    property int flatpakCount: 0
    property int brewCount: 0               // Bazzite
    property real totalSize: 0

    // chargé à la première ouverture de l'onglet, puis gardé 10 min
    function ensureLoaded() {
        if (!root.loadedAt || Date.now() - root.loadedAt.getTime() > 600000) root.reload();
    }
    function reload() {
        if (proc.running) return;
        root.loading = true;
        proc.running = true;
    }

    // paquets qu'il vaut mieux ne jamais retirer à la légère
    function isCore(name) {
        if (Distro.ostree) return /^(hyprland|quickshell|sddm|lumic-xwayland|xdg-desktop-portal-hyprland)$/.test(name);
        return /^(linux(-[a-z0-9]+)?|linux-firmware|glibc|systemd|systemd-libs|pacman|base|bash|coreutils|filesystem|sudo|grub|mkinitcpio|dracut|limine|hyprland|quickshell|mesa|nvidia.*|networkmanager|util-linux|shadow|pam)$/.test(name);
    }

    function removeCommand(p) {
        const q = UpdatesX._q;
        if (p.source === "flatpak")
            return "flatpak uninstall " + (p.installation === "user" ? "--user " : "--system ") + q(p.name);
        if (Distro.ostree)
            return "sh " + q(Quickshell.shellDir + "/scripts/pkg-ostree.sh") + " remove "
                 + (p.source !== "brew" ? "rpm-ostree" : p.installation === "cask" ? "cask" : "brew") + " " + q(p.name);
        // -Rs : retire aussi les dépendances devenues inutiles ; garde les
        // fichiers de config modifiés en .pacsave (pas de -n)
        return "sudo pacman -Rs " + q(p.name);
    }
    function remove(p) { UpdatesX.runPkgOp("Désinstallation de " + p.name, root.removeCommand(p)); }

    // dépendance -> installé explicitement (et inversement)
    function setExplicit(p, explicit) {
        UpdatesX.runPkgOp((explicit ? "Garder " : "Marquer comme dépendance : ") + p.name,
                          "sudo pacman -D " + (explicit ? "--asexplicit " : "--asdeps ") + UpdatesX._q(p.name));
    }

    function pageUrl(p) {
        const n = encodeURIComponent(p.name);
        return p.source === "aur" ? "https://aur.archlinux.org/packages/" + n
             : p.source === "flatpak" ? "https://flathub.org/apps/" + n
             : p.source === "brew" ? "https://formulae.brew.sh/" + (p.installation === "cask" ? "cask/" : "formula/") + n
             : Distro.ostree ? (UpdatesX.isCritical(p.name) ? "https://github.com/ublue-os/bazzite/releases" : "https://packages.fedoraproject.org/pkgs/" + n + "/")
             : "https://archlinux.org/packages/?q=" + n;
    }

    Process {
        id: proc
        command: ["sh", Quickshell.shellDir + "/scripts/list-installed.sh"]
        stdout: StdioCollector {
            onStreamFinished: {
                const list = [];
                let ex = 0, dep = 0, aur = 0, fl = 0, br = 0, tot = 0;
                for (const l of this.text.split("\n")) {
                    const p = l.split("\t");
                    if (p.length < 9) continue;
                    const o = { source: p[0], name: p[1], version: p[2], size: parseFloat(p[3]) || 0,
                                date: (parseInt(p[4]) || 0) * 1000, explicit: p[5] === "1",
                                requiredBy: parseInt(p[6]) || 0, installation: p[7], desc: p[8],
                                search: (p[1] + "\n" + p[8]).toLowerCase() };
                    list.push(o);
                    tot += o.size;
                    if (o.source === "flatpak") fl++;
                    else { if (o.explicit) ex++; else dep++; if (o.source === "aur") aur++; else if (o.source === "brew") br++; }
                }
                if (list.length === 0) return;   // lecture ratée : garde la liste connue, nouvel essai à la réouverture
                // trié une seule fois ici, pas à chaque frappe dans l'onglet
                list.sort((a, b) => a.name.localeCompare(b.name));
                root.packages = list;
                // une app Flatpak est toujours "à toi"
                root.explicitCount = ex + fl; root.depCount = dep; root.aurCount = aur; root.flatpakCount = fl; root.brewCount = br;
                root.totalSize = tot;
                root.loadedAt = new Date();
            }
        }
        stderr: StdioCollector { id: listErr }
        onExited: code => {
            root.loading = false;
            if (code !== 0) console.warn("list-installed:", listErr.text.trim());
        }
    }

    // après une installation / désinstallation / mise à jour : liste à jour
    Connections {
        target: UpdatesX
        function onUpdateRunningChanged() { if (!UpdatesX.updateRunning && root.loadedAt) root.reload(); }
    }
}
