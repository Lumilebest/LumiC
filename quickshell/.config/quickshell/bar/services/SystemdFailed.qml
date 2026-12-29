pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Unités systemd en échec (système + utilisateur), comme le module
// systemd-failed-units de Waybar. Relu toutes les 2 min (deux appels
// systemctl, ~10 ms) et juste après chaque action.
Singleton {
    id: root

    property var units: []          // [{ unit, description, user }]
    readonly property int count: units.length

    Process {
        id: scan
        running: true
        command: ["sh", "-c",
            "echo '{\"system\":'; systemctl list-units --failed --output=json --no-pager 2>/dev/null || echo '[]';" +
            "echo ',\"user\":'; systemctl --user list-units --failed --output=json --no-pager 2>/dev/null || echo '[]'; echo '}'"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(this.text);
                    const map = (arr, user) => (arr ?? []).map(u => ({ unit: u.unit, description: u.description ?? "", user }));
                    root.units = map(d.system, false).concat(map(d.user, true));
                } catch (e) {}
            }
        }
    }
    Timer { interval: 120000; repeat: true; running: true; onTriggered: scan.running = true }
    function refresh() { scan.running = true; }

    // relu à la fin de l'action : polkit peut attendre le mot de passe longtemps
    Process { id: action; onExited: scan.running = true }
    function run(u, verb) {
        // système : polkit (pkexec) ; utilisateur : direct
        action.command = u.user ? ["systemctl", "--user", verb, u.unit]
                                : ["pkexec", "systemctl", verb, u.unit];
        action.running = true;
    }
    function restart(u) { run(u, "restart"); }
    function reset(u) { run(u, "reset-failed"); }
    function journal(u) {
        Quickshell.execDetached(["kitty", "--start-as=normal", "--hold", "journalctl",
                                 ...(u.user ? ["--user"] : []), "-u", u.unit, "-n", "200", "--no-pager"]);
    }
}
