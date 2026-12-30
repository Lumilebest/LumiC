//@ pragma UseQApplication
import QtQuick
import Quickshell
import Quickshell.Io
import qs.main   // jamais utilisé directement : fait surveiller les fichiers du shell par Quickshell
// Point d'entrée, volontairement minuscule : il ne dépend d'aucun autre fichier.
// Le shell est dans main/Main.qml. En QML, une erreur dans un seul service
// empêche tout le reste de charger ; dans ce cas on charge la copie de la
// dernière version qui marchait (scripts/save-good.sh) : rien ne disparaît.
// Les modules, menus et fenêtres sont isolés un par un, eux (services/Parts.qml).
//   qs -p ~/.config/quickshell/bar ipc call shell state   -> ok | partiel | secours | panne
// partiel : un module, menu ou fenêtre est cassé, le reste tourne (services/Parts.qml)
ShellRoot {
    id: root

    readonly property string goodDir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/lumishell/shell-ok"
    property string state: "ok"
    property string error: ""        // « services/Audio.qml, ligne 12 : … »

    function _short(text) {
        // première vraie erreur : les « Type X unavailable » n'en sont que les conséquences
        for (const l of text.split("\n")) {
            const m = l.match(/(?:qs:@\/qs\/|\/shell-ok\/)(\S+?\.qml):(\d+)(?::\d+)?: (.+)/);
            if (m && !/^Type \S+ unavailable/.test(m[3])) return m[1] + ", ligne " + m[2] + " : " + m[3];
        }
        return text.trim().split("\n")[0];
    }
    function _load(url) {
        const c = Qt.createComponent(url);
        if (c.status === Component.Ready) return c;
        const e = c.errorString();
        console.error("LumiShell ne charge pas :", e);
        if (root.error === "") root.error = root._short(e);
        return null;
    }
    function _rescue() {
        root.state = "secours";
        main.component = root._load("file://" + root.goodDir + "/main/Main.qml") ?? panic;
        if (main.component === panic) root.state = "panne";
        else tell.start();
    }

    LazyLoader { id: main }
    Component.onCompleted: {
        const live = root._load(Qt.resolvedUrl("main/Main.qml"));
        if (live) main.component = live; else root._rescue();
        main.active = true;
    }

    // chargé mais impossible à créer (LazyLoader crée l'objet après ce fichier)
    Timer {
        interval: 5000; running: root.state === "ok"
        onTriggered: {
            if (main.item) return;
            root.error = "main/Main.qml ne démarre pas";
            main.active = false;
            root._rescue();
            main.active = true;
        }
    }

    // stable depuis 20 s : cette version devient la copie de secours
    Timer {
        interval: 20000; running: root.state === "ok"
        onTriggered: if (main.item?.healthy) Quickshell.execDetached(["bash", Quickshell.shellDir + "/scripts/save-good.sh", Quickshell.shellDir, root.goodDir])
    }
    // délai : les notifications sont affichées par le shell lui-même
    Timer {
        id: tell
        interval: 4000
        onTriggered: Quickshell.execDetached(["notify-send", "-a", "LumiShell", "-u", "critical", "Version de secours du shell",
            "Une erreur empêche la version actuelle de charger. La dernière qui marchait est utilisée.\n" + root.error])
    }

    IpcHandler {
        target: "shell"
        function state(): string { return root.state === "ok" && main.item?.healthy === false ? "partiel" : root.state; }
        function error(): string { return root.error || (main.item?.brokenText ?? ""); }
    }

    // ni version actuelle, ni copie : au moins dire pourquoi
    Component {
        id: panic
        PanelWindow {
            anchors { top: true; left: true; right: true }
            implicitHeight: 32
            color: "#2a1a1e"
            Text {
                anchors.centerIn: parent
                width: Math.min(implicitWidth, parent.width - 24); elide: Text.ElideRight
                textFormat: Text.PlainText
                text: "LumiShell ne charge pas : " + root.error
                color: "#ff8e8e"; font.pixelSize: 13
            }
        }
    }
}
