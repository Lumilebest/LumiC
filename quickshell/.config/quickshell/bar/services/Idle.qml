pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Veille automatique on/off (tuile "Veille auto" du centre de contrôle,
// IPC "idle"). Désactiver la veille = tenir un verrou systemd
// "idle" (systemd-inhibit) tant que le shell tourne : hypridle le
// respecte (ignore_systemd_inhibit = false) et suspend alors tous ses
// listeners -> ni baisse de luminosité, ni verrou, ni écran éteint, ni
// mise en veille. Un verrou systemd plutôt qu'un IdleInhibitor Wayland :
// ce dernier n'agit que tant que sa surface est visible, or la barre est
// masquée par un jeu en plein écran.
// Le verrou meurt avec le shell, même s'il plante : `cat` s'arrête dès que
// son entrée, tenue par le shell, se ferme (`sleep infinity` survivait à un
// plantage et la veille ne revenait plus). État persisté dans Store.idleDisabled.
Singleton {
    id: root

    // true = veille automatique active (comportement normal)
    readonly property bool enabled: !(Store.idleDisabled ?? false)

    function setEnabled(v) { Store.idleDisabled = !v; }
    function toggle() { setEnabled(!root.enabled); }

    // Pas de binding sur running : on le réassigne aussi à la relance,
    // ce qui casserait un binding. État appliqué explicitement.
    function _sync() { inhibitor.running = Store.ready && !root.enabled; }
    onEnabledChanged: _sync()
    Connections {
        target: Store
        function onReadyChanged() { root._sync(); }
    }
    Component.onCompleted: _sync()

    Process {
        id: inhibitor
        command: ["systemd-inhibit", "--what=idle", "--who=LumiShell",
                  "--why=Veille automatique désactivée depuis LumiShell",
                  "--mode=block", "cat"]
        stdinEnabled: true
        // cat tué ou systemd-inhibit absent : on relance tant que
        // l'utilisateur veut la veille désactivée
        onExited: if (Store.ready && !root.enabled) restartTimer.restart()
    }

    Timer {
        id: restartTimer
        interval: 2000
        onTriggered: root._sync()
    }
}
