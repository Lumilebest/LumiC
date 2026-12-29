import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import qs.services as Services
import qs.ui
WlSessionLockSurface {
    id: surface
    required property LockAuth auth
    color: Services.Theme.bg

    readonly property string wallpaperPath: {
        const m = Services.WallpaperX.currentPerScreen || ({});
        const n = surface.screen ? surface.screen.name : "";
        let p = m[n];
        if (!p) { const k = Object.keys(m); if (k.length) p = m[k[0]]; }
        return p || "";
    }

    Item {
        id: root
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => surface.auth.handleKey(event)
        Component.onCompleted: forceActiveFocus()

        // Clic n'importe où = reprendre le focus clavier
        MouseArea { anchors.fill: parent; onPressed: root.forceActiveFocus() }

        Rectangle {
            anchors.fill: parent
            color: Services.Theme.bg
        }

        Image {
            id: wall
            anchors.fill: parent
            visible: false
            asynchronous: true
            cache: false
            fillMode: Image.PreserveAspectCrop
            // décodage à la taille de l'écran (et pas le 4K complet) : moins de VRAM
            sourceSize: Qt.size(Math.max(1, Math.round(surface.width)), Math.max(1, Math.round(surface.height)))
            source: (Services.LockConfig.showWallpaper && surface.wallpaperPath !== "")
                    ? "file://" + surface.wallpaperPath.split("/").map(encodeURIComponent).join("/") : ""
        }
        MultiEffect {
            anchors.fill: parent
            source: wall
            visible: wall.status === Image.Ready
            blurEnabled: Services.LockConfig.blur
            blur: Services.LockConfig.blurAmount
            blurMax: 64
        }
        Rectangle {
            anchors.fill: parent
            color: Services.Theme.bg
            opacity: Services.LockConfig.dim
        }

        Column {
            anchors.centerIn: parent
            spacing: 28

            // Modules configurables (config/lock.json -> "widgets")
            Repeater {
                model: Services.LockConfig.widgets
                Loader {
                    required property string modelData
                    anchors.horizontalCenter: parent.horizontalCenter
                    // `shown` et non `visible` : visible tient compte du parent,
                    // un Loader masqué ne verrait jamais son contenu visible
                    visible: item?.shown ?? true
                    source: /^[A-Za-z0-9_]+$/.test(modelData)
                            ? Qt.resolvedUrl("widgets/" + modelData + ".qml") : ""
                }
            }

            Text {
                visible: Services.LockConfig.showUser
                anchors.horizontalCenter: parent.horizontalCenter
                text: "󰀄  " + Quickshell.env("USER")
                color: Services.Theme.textDim
                font.pixelSize: 15
            }

            Item {
                id: inputBox
                anchors.horizontalCenter: parent.horizontalCenter
                width: 340; height: 56
                property real shakeX: 0
                transform: Translate { x: inputBox.shakeX }

                readonly property color borderCol: surface.auth.status === "fail" || surface.auth.status === "error"
                    ? Services.Theme.danger
                    : surface.auth.status === "busy" ? Services.Theme.accent3 : Services.Theme.accent

                Rectangle {
                    anchors.fill: parent
                    radius: Services.Theme.radius
                    color: Qt.rgba(Services.Theme.surface.r, Services.Theme.surface.g, Services.Theme.surface.b, 0.9)
                    border.width: 1
                    border.color: inputBox.borderCol
                    Behavior on border.color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
                }

                Text {
                    anchors.centerIn: parent
                    visible: surface.auth.buffer.length === 0
                    text: surface.auth.status === "busy" ? "Vérification…" : "󰌾  Mot de passe"
                    color: Services.Theme.textDim
                    font.pixelSize: 15
                }

                Row {
                    anchors.centerIn: parent
                    spacing: 8
                    Repeater {
                        model: Math.min(surface.auth.buffer.length, 20)
                        Rectangle { width: 10; height: 10; radius: 5; color: Services.Theme.accent }
                    }
                }

                SequentialAnimation {
                    id: shake
                    NumberAnimation { target: inputBox; property: "shakeX"; to: -14; duration: 50 }
                    NumberAnimation { target: inputBox; property: "shakeX"; to: 14; duration: 80 }
                    NumberAnimation { target: inputBox; property: "shakeX"; to: -8; duration: 70 }
                    NumberAnimation { target: inputBox; property: "shakeX"; to: 0; duration: 50 }
                }
                Connections {
                    target: surface.auth
                    function onFailed() { shake.restart(); }
                }
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                height: 18
                text: surface.auth.message
                color: Services.Theme.danger
                font.pixelSize: 14
            }
        }
    }
}
