import QtQuick
import Quickshell.Widgets
import qs.services as Services
import qs.ui
// Ligne de classement (processus) : icône de l'appli, nom + sous-titre,
// valeur à droite, bouton « Terminer » au survol (si killable). Le fond se
// remplit en proportion de `fraction` (0..1). Largeur imposée par l'appelant.
Rectangle {
    id: root
    property string name: ""
    property string sub: ""
    property string valueText: ""
    property color accent: Services.Theme.popupAccent
    property real fraction: 0
    property bool killable: false
    property bool killArmed: false     // 1er clic fait, en attente de confirmation
    signal killRequested()

    height: 44
    radius: Services.Theme.radiusS
    color: area.containsMouse ? Services.Theme.surfaceHi : Services.Theme.bgAlt
    Behavior on color { ColorAnimation { duration: 120 } }

    // découpé par l'arrondi : une petite part reste un fin liseré à gauche
    ClippingRectangle {
        anchors.fill: parent
        radius: root.radius
        color: "transparent"
        Rectangle {
            width: parent.width * Math.max(0, Math.min(1, root.fraction))
            height: parent.height
            color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.16)
            Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
        }
    }

    IconBadge {
        id: badge
        anchors.left: parent.left; anchors.leftMargin: 9
        anchors.verticalCenter: parent.verticalCenter
        size: 28
        app: root.name
        tone: root.accent
    }
    Text {
        id: valueLabel
        anchors.right: parent.right; anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        text: root.valueText
        color: Services.Theme.text
        font.pixelSize: 13; font.weight: Font.Bold
    }
    Text {
        id: killBtn
        visible: root.killable && area.containsMouse
        anchors.right: valueLabel.left; anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        text: root.killArmed ? "Confirmer ?" : "Terminer"
        color: Services.Theme.danger
        font.pixelSize: 11; font.weight: Font.Bold
        MouseArea {
            anchors.fill: parent; anchors.margins: -6
            cursorShape: Qt.PointingHandCursor
            onClicked: root.killRequested()
        }
    }
    Column {
        anchors.left: badge.right; anchors.leftMargin: 10
        anchors.right: killBtn.visible ? killBtn.left : valueLabel.left; anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        Text { text: root.name; color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold; elide: Text.ElideRight; width: parent.width }
        Text { visible: root.sub.length > 0; text: root.sub; color: Services.Theme.textDim; font.pixelSize: 11; elide: Text.ElideRight; width: parent.width }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
    }
}
