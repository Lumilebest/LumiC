import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Pam

// Saisie + authentification PAM, partagées entre tous les écrans
// (un seul buffer, une seule session PAM).

Scope {
    id: root
    required property WlSessionLock lock

    property string buffer: ""
    property string status: ""      // "" | busy | fail | error
    property int failCount: 0
    property int cooldown: 0        // secondes de blocage après trop d'échecs
    signal failed()

    readonly property string message: {
        if (cooldown > 0) return "Réessaie dans " + cooldown + " s";
        if (status === "fail") return "Mot de passe incorrect";
        if (status === "error") return "Erreur d'authentification (PAM)";
        return "";
    }

    function reset() {
        buffer = ""; status = ""; failCount = 0; cooldown = 0;
        if (pam.active) pam.abort();
    }

    function submit() {
        if (pam.active || cooldown > 0 || buffer.length === 0) return;
        status = "busy";
        if (!pam.start()) { status = "error"; buffer = ""; }
    }

    function handleKey(event) {
        event.accepted = true;
        if (pam.active || cooldown > 0) return;
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { submit(); return; }
        if (status === "fail" || status === "error") status = "";
        if (event.key === Qt.Key_Backspace) {
            // par caractère et non par unité UTF-16
            buffer = (event.modifiers & Qt.ControlModifier) ? "" : Array.from(buffer).slice(0, -1).join("");
        } else if (event.key === Qt.Key_Escape) {
            buffer = "";
        } else if (event.text.length > 0 && !/[\x00-\x1f\x7f]/.test(event.text)) {
            buffer += event.text;
        }
        if (buffer.length > 0) forget.restart();
    }

    // Saisie abandonnée : effacée au bout de 30 s sans frappe
    Timer {
        id: forget
        interval: 30000
        onTriggered: if (!pam.active) root.buffer = ""
    }

    PamContext {
        id: pam
        config: "lumishell-lock"
        configDirectory: Quickshell.shellDir + "/pam"
        onPamMessage: { if (responseRequired) respond(root.buffer); }
        onCompleted: result => {
            root.buffer = "";
            if (result === PamResult.Success) {
                root.status = "";
                root.failCount = 0;
                root.lock.locked = false;
            } else if (result === PamResult.Error) {
                root.status = "error";
            } else {
                root.status = "fail";
                root.failCount++;
                if (root.failCount >= 3) root.cooldown = Math.min(30, (root.failCount - 2) * 5);
                root.failed();
            }
        }
        onError: { root.buffer = ""; root.status = "error"; }
    }

    // PAM bloqué (fprintd, réseau…) : on abandonne au bout de 15 s pour rendre la main
    Timer {
        interval: 15000
        running: root.status === "busy"
        onTriggered: { if (pam.active) pam.abort(); root.buffer = ""; root.status = "error"; }
    }

    Timer {
        interval: 1000; repeat: true
        running: root.cooldown > 0
        onTriggered: root.cooldown--
    }
}
