import QtQuick
import Quickshell
import qs.components as Components
import qs.services as Services
import qs.modules.panels
import qs.ui
// Le bouton central, d'un seul tenant : lecture en cours (s'il y en a une),
// heure, date et notifications. Un clic n'importe où ouvre le menu central.
//   clic milieu = piste suivante pendant la lecture, sinon « Ne pas déranger »
//   molette     = piste suivante / précédente pendant la lecture
Components.Pill {
    id: root
    hue: Services.Theme.pink
    // heure seule quand une lecture en cours occupe le bouton
    readonly property bool compact: media.shown
    readonly property var m: Services.MediaX
    implicitWidth: row.implicitWidth + (compact ? 18 : 24)
    clip: true
    active: Services.PopupManager.isOpenFor(root)
    onClicked: Services.PopupManager.toggleFor(root, centerPanelComponent, Services.Theme.menuL)

    onMiddleClicked: {
        if (!media.shown) Services.NotificationsX.setDnd(!Services.NotificationsX.dndEnabled, 0);
        else if (m.canGoNext) m.next();
    }
    onWheelStep: (dir) => {
        if (!media.shown) return;
        if (dir < 0 && m.canGoNext) m.next();
        else if (dir > 0 && m.canGoPrevious) m.previous();
    }
    function fmt(s) {
        s = Math.max(0, Math.floor(s));
        return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0");
    }

    // Seules les minutes sont affichées (hh:mm) : SystemClock (natif
    // Quickshell) se réveille une fois par minute, calé sur le changement
    // de minute.
    SystemClock { id: clock; precision: SystemClock.Minutes }
    readonly property date now: clock.date

    readonly property Component centerPanelComponent: Services.Parts.panel("CenterPanel")

    readonly property var fr: Qt.locale("fr_FR")
    function weekNumber(d) {
        const t = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()));
        const day = t.getUTCDay() || 7;
        t.setUTCDate(t.getUTCDate() + 4 - day);
        const y0 = new Date(Date.UTC(t.getUTCFullYear(), 0, 1));
        return Math.ceil(((t - y0) / 86400000 + 1) / 7);
    }
    tip: ({
        title: fr.toString(now, "dddd d MMMM yyyy"),
        rows: (media.shown ? [["Titre", m.title], ["Artiste", m.artist || "—"]]
            .concat(m.length > 0 ? [["Position", fmt(m.position) + " / " + fmt(m.length)]] : []) : []).concat([
            ["Semaine", String(weekNumber(now))],
            ["Notifications", Services.NotificationsX.history.length + (Services.NotificationsX.dndEnabled ? "  · ne pas déranger" : "")],
            media.shown ? ["Clic milieu / molette", "suivant / piste"] : ["Clic milieu", "ne pas déranger"]
        ])
    })

    readonly property int notifs: Services.NotificationsX.history.length
    readonly property bool dnd: Services.NotificationsX.dndEnabled
    function cap(t) { return t.charAt(0).toUpperCase() + t.slice(1); }

    // Heure en grand, jour et date empilés à côté, puis les notifications.
    Row {
        id: row
        anchors.centerIn: parent
        spacing: 10

        MediaModule {
            id: media
            anchors.verticalCenter: parent.verticalCenter
            hue: root.hue
            active: root.active
        }
        Rectangle {
            visible: media.shown
            anchors.verticalCenter: parent.verticalCenter
            width: 1; height: 16
            color: Services.Theme.hairline
        }

        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 1
            Text {
                text: Qt.formatTime(root.now, "hh")
                color: Services.Theme.text
                font.pixelSize: root.compact ? 16 : 20; font.weight: Font.Bold
            }
            Text {
                text: ":"
                color: root.hue
                font.pixelSize: root.compact ? 16 : 20; font.weight: Font.Bold
            }
            Text {
                text: Qt.formatTime(root.now, "mm")
                color: Services.Theme.text
                font.pixelSize: root.compact ? 16 : 20; font.weight: Font.Bold
            }
        }

        Column {
            visible: !root.compact
            anchors.verticalCenter: parent.verticalCenter
            spacing: -1
            Text {
                text: root.cap(root.fr.toString(root.now, "dddd"))
                color: Services.Theme.text
                font.pixelSize: 11; font.weight: Font.Bold
            }
            Text {
                text: root.fr.toString(root.now, "d MMMM")
                color: Services.Theme.textDim
                font.pixelSize: 11; font.weight: Font.Medium
            }
        }

        // nombre de notifications, ou cloche barrée en « ne pas déranger »
        Rectangle {
            visible: root.dnd || root.notifs > 0
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(height, badge.implicitWidth + 10)
            height: 18; radius: 9
            color: Qt.rgba(root.hue.r, root.hue.g, root.hue.b, 0.18)
            Text {
                id: badge
                anchors.centerIn: parent
                text: root.dnd ? "󰂛" : root.notifs > 99 ? "99+" : root.notifs
                color: root.hue
                font.pixelSize: 11; font.weight: Font.Bold
            }
        }
    }
}
