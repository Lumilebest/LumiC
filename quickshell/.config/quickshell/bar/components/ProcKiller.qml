import QtQuick
import Quickshell.Io
import qs.services as Services
// « Terminer » en deux clics : le premier arme pour 3 s, le second termine.
// La liste se retrie en permanence, on retient donc le PID et non la ligne,
// avec l'heure de lancement du processus : si le noyau a réattribué le PID
// entre-temps, rien n'est tué.
Item {
    id: root
    visible: false
    property string armedPid: ""
    property string _start: ""      // heure de lancement relevée au 1er clic

    // terminer l'un d'eux ferme la session ou la barre
    readonly property var protectedNames: ["Hyprland", "start-hyprland", "quickshell", "qs", "systemd", "sddm"]
    function killable(proc) {
        return !!proc && !protectedNames.includes(proc.name ?? "") && !protectedNames.includes(proc.app ?? "");
    }

    function request(pid) {
        if (check.running) return;
        const p = String(pid);
        if (armedPid !== p) { armedPid = p; _start = ""; }
        disarm.restart();
        check.command = ["cat", "/proc/" + p + "/stat"];
        check.running = true;
    }

    Timer { id: disarm; interval: 3000; onTriggered: root.armedPid = "" }

    Process {
        id: check
        stdout: StdioCollector {
            onStreamFinished: {
                // champ 22, compté après la dernière « ) » (le nom peut en contenir)
                const t = this.text;
                const start = t.slice(t.lastIndexOf(")") + 2).split(" ")[19] ?? "";
                if (!root.armedPid) return;
                if (start && !root._start) { root._start = start; return; }
                if (start && start === root._start) Services.SystemStats.killProcess(root.armedPid);
                root.armedPid = "";
            }
        }
    }
}
