pragma Singleton
import QtQuick
import QtCore

// Réglages et palette : theme.conf.user (écrit par le shell) puis `config`
// (theme.conf, fourni par SDDM). Tout y arrive sous forme de texte, et une
// valeur absente ou invalide laisse la valeur par défaut.
QtObject {
    id: root
    readonly property string dataUrl: "file://" + (config["dataDir"] || "/var/lib/lumishell-sddm")
    property Component reader: Component { Settings {} }
    readonly property var user: reader.createObject(root, { location: dataUrl + "/theme.conf.user" })

    function str(k, d) {
        for (const v of [user?.value(k), config[k]])
            if (v !== undefined && v !== null && String(v) !== "") return String(v);
        return d;
    }
    function flag(k, d) { return str(k, d ? "true" : "false").toLowerCase() === "true"; }
    function num(k, d, min, max) { const n = Number(str(k, d)); return isNaN(n) ? d : Math.max(min, Math.min(max, n)); }
    function col(k, d) { const v = str(k, d); try { Qt.color(v); return v; } catch (e) { return d; } }
    function alpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a); }

    readonly property color bg: col("bg", "#0a0712")
    readonly property color bgAlt: col("bgAlt", "#140e21")
    readonly property color surface: col("surface", "#2b2044")
    readonly property color surfaceHi: col("surfaceHi", "#3d2e5e")
    readonly property color accent: col("accent", "#b368ff")
    readonly property color accent3: col("accent3", "#2fdfc4")
    readonly property color text: col("text", "#f6f2fc")
    readonly property color textDim: col("textDim", "#b5a8d8")
    readonly property color danger: col("danger", "#fb4d6b")
    readonly property color warning: col("warning", "#fbbf24")
    readonly property real radius: num("radius", 18, 0, 60)
    readonly property string font: str("font", "Manrope")
    readonly property bool animations: flag("animations", true)
}
