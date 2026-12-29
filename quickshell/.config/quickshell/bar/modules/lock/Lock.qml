import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Écran de verrouillage natif (ext-session-lock). Tant que la session
// est verrouillée, le compositeur n'affiche QUE nos surfaces : aucune
// fenêtre ni aucun bind (hors binds "locked") ne fonctionne. Seul un
// mot de passe valide (PAM) peut déverrouiller. Si le shell plante
// verrouillé, l'écran reste verrouillé (comportement voulu) et le shell
// relancé reprend le verrou (voir `marker`).
//
// Déclenchement : qs ipc call lock lock   (bind Super+L, hypridle...)
// Volontairement AUCUN "unlock" exposé en IPC.

Scope {
    id: root

    function lockNow() {
        if (session.locked) return;
        authCtl.reset();
        // Un rechargement à chaud recrée WlSessionLock avec locked = false,
        // donc OUVRE la session : fichiers non surveillés sous verrou.
        Quickshell.watchFiles = false;
        session.locked = true;
        if (session.locked) marker.setText(root._sessionId);
        else Quickshell.watchFiles = true;   // verrou refusé
    }

    // Témoin « session verrouillée » (en RAM) : relu au démarrage pour
    // reprendre le verrou après un plantage. Il porte l'identifiant de la
    // session Hyprland, un témoin d'une session précédente est ignoré.
    readonly property string _sessionId: "locked " + (Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") ?? "")
    FileView {
        id: marker
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/lumishell-lock-state"
        printErrors: false
        blockWrites: true
        property bool _read: false
        onLoaded: {
            if (_read) return;
            _read = true;
            if (text() === root._sessionId) lockedProc.running = true;
        }
        onLoadFailed: _read = true
    }
    // hyprlock a pu prendre le relais puis déverrouiller : on ne reprend le
    // verrou que si Hyprland ne répond pas clairement « non verrouillé »
    Process {
        id: lockedProc
        command: ["timeout", "2", "hyprctl", "locked"]
        stdout: StdioCollector { id: lockedOut }
        onExited: if (lockedOut.text.trim() !== "false") root.lockNow(); else root._released()
    }

    function _released() {
        marker.setText("");
        Quickshell.watchFiles = true;
    }
    // Verrou refusé ou repris par un autre (hyprlock) : aucun signal
    Timer {
        interval: 2000; repeat: true
        running: !Quickshell.watchFiles
        onTriggered: if (!session.locked) root._released()
    }

    WlSessionLock {
        id: session
        // seul signal émis au déverrouillage (lockStateChanged ne l'est pas)
        onSecureStateChanged: if (!session.secure) root._released()
        LockSurface { auth: authCtl }
    }

    LockAuth { id: authCtl; lock: session }

    IpcHandler {
        target: "lock"
        function lock(): void { root.lockNow(); }
        // lecture directe : une liaison sur session.locked resterait à true
        // après le déverrouillage, et hypridle ne verrouillerait plus
        function isLocked(): bool { return session.locked; }
    }
}
