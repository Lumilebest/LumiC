pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Mise à jour du shell depuis son dépôt git (scripts/shell-update.sh).
// Vérifie toutes les heures ; en automatique (Store.shellAutoUpdate), installe
// quand rien n'est dérangé : ni jeu, ni plein écran, ni menu ouvert, ni
// verrouillage, ni mise à jour du système en cours.
Singleton {
    id: root

    property bool available: false        // le shell vient d'un dépôt git suivi
    property bool fetchOk: true
    property int behind: 0
    property int ahead: 0
    property int conflicts: 0             // fichiers modifiés ici et par la mise à jour
    property bool bad: false              // cette version n'a pas démarré la dernière fois
    property string remote: ""
    property var log: []
    property var lastChecked: null
    property bool failed: false
    readonly property bool checking: checkProc.running
    property bool applying: false

    readonly property bool canApply: available && behind > 0 && ahead === 0 && conflicts === 0 && !applying
    readonly property string status: applying ? "Mise à jour en cours…"
        : checking && !lastChecked ? "Vérification…"
        : behind > 0 && ahead > 0 ? "Tes commits et ceux du dépôt divergent : à fusionner avec git"
        : conflicts > 0 ? "Tes modifications touchent les mêmes fichiers : commit d'abord"
        : bad ? "La dernière version ne démarrait pas : annulée"
        : failed ? "La mise à jour a échoué"
        : behind > 0 ? behind + (behind > 1 ? " nouveautés" : " nouveauté") + (log.length > 0 ? " · " + log[0] : "")
        : !fetchOk ? "Dépôt injoignable"
        : ahead > 0 ? "À jour · " + ahead + " commit" + (ahead > 1 ? "s" : "") + " à envoyer"
        : "À jour"

    function refresh() { if (!checkProc.running && !root.applying) checkProc.running = true; }
    function refreshIfStale() {
        if (!root.lastChecked || Date.now() - root.lastChecked.getTime() > 10 * 60000) root.refresh();
    }
    function apply() {
        if (!root.canApply || UpdatesX.updateRunning || checkProc.running) return;
        root.applying = true;
        root.failed = false;
        Quickshell.watchFiles = false;    // pas de rechargement au milieu de l'écriture des fichiers
        mergeProc.command = ["bash", root._script, "merge", root.remote];
        mergeProc.running = true;
    }

    readonly property string _script: Quickshell.shellDir + "/scripts/shell-update.sh"
    function _read(text) {
        const o = { log: [] };
        for (const l of text.split("\n")) {
            const i = l.indexOf("=");
            if (i < 1) continue;
            const k = l.slice(0, i), v = l.slice(i + 1);
            if (k === "log") o.log.push(v); else o[k] = v;
        }
        return o;
    }

    property string _notified: ""
    Process {
        id: checkProc
        command: ["bash", root._script, "check"]
        stdout: StdioCollector {
            onStreamFinished: {
                const o = root._read(this.text);
                root.available = o.repo === "1";
                if (!root.available) return;
                root.fetchOk = o.fetch === "1";
                root.behind = Number(o.behind) || 0;
                root.ahead = Number(o.ahead) || 0;
                root.conflicts = root.behind > 0 ? Number(o.conflict) || 0 : 0;
                root.bad = o.bad === "1" && root.behind > 0;
                root.failed = false;   // un échec passager est retenté après chaque vérification
                root.remote = o.remote || "";
                root.log = o.log;
                root.lastChecked = new Date();
                // prévenir une fois par version, seulement si elle ne s'installera pas seule
                if (root.behind > 0 && root.remote !== root._notified && !(Store.shellAutoUpdate && root.canApply)) {
                    root._notified = root.remote;
                    Quickshell.execDetached(["notify-send", "-a", "LumiShell", "-i", "software-update-available",
                        "Mise à jour du shell disponible", root.status]);
                }
            }
        }
    }
    Process {
        id: mergeProc
        stdout: StdioCollector {
            onStreamFinished: {
                const o = root._read(this.text);
                if (o.new) {
                    // détaché : il ferme cette barre puis en lance une neuve
                    Quickshell.execDetached(["setsid", "-f", "bash", root._script, "restart",
                        String(Quickshell.processId), o.old, o.new, o.need || "0"]);
                    return;
                }
                Quickshell.watchFiles = true;
                root.applying = false;
                root.failed = o.locked !== "1";   // verrouillé : simple report
            }
        }
    }

    Timer { interval: 30000; running: true; onTriggered: root.refresh() }
    Timer { interval: 60 * 60 * 1000; running: true; repeat: true; onTriggered: root.refresh() }
    Timer {
        interval: 60000; repeat: true
        running: Store.shellAutoUpdate && root.canApply && !root.bad && !root.failed
        onTriggered: if (!GameMode.gameRunning && !NotificationsX.fullscreenActive && !Privacy.screen && !PopupManager.visible
                         && !UpdatesX.updateRunning && !UpdatesX.prefetching) root.apply()
    }
}
