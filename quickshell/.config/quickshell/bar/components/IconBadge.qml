import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.services as Services
import qs.ui
// Pastille ronde : une icône (icon), ou celle d'une application (app), avec
// son initiale pour repli. `on` = pleine, pour un état actif.
Rectangle {
    id: root
    property string icon: ""
    property string app: ""
    property bool on: false
    property color tone: Services.Theme.popupAccent
    property int size: 34

    readonly property string appIcon: {
        if (!app) return "";
        const e = DesktopEntries.heuristicLookup(app);
        return (e?.icon ? Quickshell.iconPath(e.icon, true) : "") || Quickshell.iconPath(app.toLowerCase(), true);
    }

    width: size; height: size; radius: size / 2
    color: on ? tone : Qt.rgba(tone.r, tone.g, tone.b, 0.16)
    Behavior on color { ColorAnimation { duration: 160 } }

    IconImage {
        visible: root.appIcon !== ""
        anchors.centerIn: parent
        implicitSize: Math.round(root.size * 0.64)
        source: root.appIcon
    }
    Text {
        visible: root.appIcon === ""
        anchors.centerIn: parent
        text: root.icon || root.app.charAt(0).toUpperCase()
        color: root.on ? Services.Theme.bg : root.tone
        font.pixelSize: Math.round(root.size * (root.icon ? 0.48 : 0.42)); font.weight: Font.Bold
    }
}
