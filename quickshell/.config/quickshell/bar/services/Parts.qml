pragma Singleton
import QtQuick
import Quickshell

// Charge séparément chaque morceau du shell (module de la barre, menu, fenêtre) :
// un fichier cassé ne fait tomber que lui. Il est remplacé par sa dernière version
// qui marchait (copie de scripts/save-good.sh), sinon par une icône d'alerte.
// Ne dépend d'aucun autre service, sauf Theme pour les couleurs.
Singleton {
    id: root

    property var broken: []          // [{ path, error, old }] ; old = ancienne version utilisée
    readonly property string brokenText: broken.map(b => b.error).join("\n")

    readonly property string _old: "file://" + (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/lumishell/shell-ok/parts/"
    property var _cache: ({})        // jamais réassigné : lu depuis des liaisons

    function _short(text) {
        for (const l of text.split("\n")) {
            const m = l.match(/(?:qs:@\/qs\/|\/shell-ok\/(?:parts\/)?)(\S+?\.qml):(\d+)(?::\d+)?: (.+)/);
            if (m && !/^Type \S+ unavailable/.test(m[3])) return m[1] + ", ligne " + m[2] + " : " + m[3];
        }
        return text.trim().split("\n")[0];
    }

    // Component prêt à l'emploi, ou null. path : depuis la racine, ex. "modules/bar/WifiModule.qml"
    function component(path) {
        if (path in root._cache) return root._cache[path];
        // root comme parent : sans lui, le composant est détruit avec le menu qui l'a
        // demandé, et le cache garde une coquille vide (onglets vides à la réouverture)
        let c = Qt.createComponent(Qt.resolvedUrl("../" + path), Component.PreferSynchronous, root);
        if (c.status !== Component.Ready) {
            const e = c.errorString();
            console.error("morceau cassé :", path, e);
            c = Qt.createComponent(root._old + path, Component.PreferSynchronous, root);
            if (c.status !== Component.Ready) c = null;
            const b = { path: path, error: root._short(e), old: c !== null };
            Qt.callLater(() => { root.broken = root.broken.concat([b]); tell.restart(); });   // hors de la liaison en cours
        }
        root._cache[path] = c;
        return c;
    }
    function panel(name) { return root.component("modules/panels/" + name + ".qml") ?? brokenPanel; }
    function create(path, parent, props) {
        const c = root.component(path);
        return c ? c.createObject(parent, props ?? {}) : null;
    }

    // laisse le temps aux notifications du shell de démarrer
    Timer {
        id: tell
        interval: 4000
        onTriggered: Quickshell.execDetached(["notify-send", "-a", "LumiShell", "-u", "critical",
            root.broken.length > 1 ? root.broken.length + " morceaux du shell sont cassés" : "Un morceau du shell est cassé",
            root.broken.map(b => b.error + (b.old ? "\n→ ancienne version utilisée" : "\n→ désactivé")).join("\n") + "\nLe reste fonctionne normalement."])
    }

    Component {
        id: brokenPanel
        Text {
            width: 312
            padding: 12
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: "Ce menu est cassé, le reste du shell fonctionne.\n\n" + root.brokenText
            color: Theme.warning
            font.pixelSize: 13; font.family: Theme.fontFamily
        }
    }
}
