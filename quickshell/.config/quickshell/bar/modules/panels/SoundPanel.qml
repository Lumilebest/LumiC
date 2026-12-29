import QtQuick
import Quickshell.Widgets
import qs.services as Services
import qs.components as Components
import qs.ui
Item {
    id: root
    implicitHeight: col.implicitHeight

    readonly property bool hasArt: Services.MediaX.artUrl.toString().length > 0

    Component.onCompleted: Services.Visualizer.active = true
    Component.onDestruction: Services.Visualizer.active = false

    // --- Fond : géré par Popup.qml (voir property backgroundSource),
    // qui a accès au radius exact du card et peut couvrir toute la
    // surface du popup sans dépendre des marges internes du contenu.

    Column {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 12

        Components.PanelHeader {
            kicker: "Son"
            title: Services.Audio.muted ? "Muet" : Math.round(Services.Audio.volume * 100) + "%"
            sub: Services.Audio.sink ? Services.Audio.deviceLabel(Services.Audio.sink) : "Aucune sortie"
        }

        Components.HintBanner {
            visible: Services.SystemStats.warmedUp && Services.Audio.sink === null
            critical: true
            title: "Aucune sortie audio détectée"
            text: "PipeWire ne tourne pas, ou aucun périphérique n'est disponible. Relance les services audio :"
            command: "systemctl --user enable --now pipewire pipewire-pulse wireplumber"
        }
        Components.HintBanner {
            visible: Services.SystemStats.lacks("cava")
            title: "Visualiseur audio indisponible"
            text: "cava est introuvable, la visualisation du son est désactivée :"
            command: "sudo pacman -S cava"
        }
        Components.HintBanner {
            visible: !Services.SystemStats.lacks("cava") && !Services.Visualizer.available
            title: "cava s'arrête au lancement"
            text: "Il est installé mais plante (config ou sortie audio). Lance-le à la main pour voir l'erreur :"
            command: "cava -p ~/.config/quickshell/bar/config/cava.conf"
        }

        // --- Volume : valeur, curseur et sortie dans une seule carte ---
        Components.AudioCard {
            width: parent.width
            title: "Volume"
            icon: "󰕾"; iconMuted: "󰝟"
            tint: Services.Theme.popupAccent
            muted: Services.Audio.muted
            volume: Services.Audio.volume
            deviceName: Services.Audio.sink ? Services.Audio.deviceLabel(Services.Audio.sink) : "Aucune sortie"
            devices: Services.Audio.availableSinks
            currentId: Services.Audio.sink ? Services.Audio.sink.id : undefined
            onVolumeRequested: (v) => Services.Audio.setVolume(v)
            onMuteToggled: Services.Audio.toggleMute()
            onDevicePicked: (d) => Services.Audio.setDefaultSink(d)
        }

        // --- Lecture : pochette, titre, commandes, progression, spectre ---
        Components.GlassTile {
            id: media
            width: parent.width
            height: mediaCol.implicitHeight + 28
            function fmt(s) {
                s = Math.max(0, Math.floor(s));
                return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0");
            }

            Column {
                id: mediaCol
                anchors.left: parent.left; anchors.right: parent.right
                anchors.top: parent.top; anchors.margins: 14
                spacing: 12

                Item {
                    width: parent.width; height: 64
                    ClippingRectangle {
                        id: discClip
                        width: 64; height: 64
                        radius: Services.Theme.radiusS
                        color: root.hasArt ? "transparent" : Services.Theme.surfaceHi
                        Image {
                            anchors.fill: parent
                            source: Services.MediaX.artUrl
                            fillMode: Image.PreserveAspectCrop
                            sourceSize: Qt.size(128, 128)
                            smooth: true; mipmap: true
                            visible: root.hasArt
                            asynchronous: true
                            cache: false
                        }
                        Text {
                            anchors.centerIn: parent
                            visible: !root.hasArt
                            text: "󰎈"; font.pixelSize: 24
                            color: Services.Theme.textDim
                        }
                    }
                    Column {
                        anchors.left: discClip.right; anchors.leftMargin: 14
                        anchors.right: controls.left; anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Components.Marquee {
                            text: Services.MediaX.title || "Aucune lecture"
                            textColor: Services.Theme.text
                            fadeColor: Services.Theme.surface
                            pixelSize: 15
                            fontWeight: Font.Bold
                            width: parent.width
                        }
                        Text {
                            visible: text.length > 0
                            text: Services.MediaX.artist
                            color: Services.Theme.textDim
                            font.pixelSize: 13
                            elide: Text.ElideRight
                            width: parent.width
                        }
                    }
                    Row {
                        id: controls
                        visible: Services.MediaX.title.length > 0
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        Components.RoundButton {
                            size: 32; icon: "󰒮"; name: "Précédent"
                            anchors.verticalCenter: parent.verticalCenter
                            opacity: Services.MediaX.canGoPrevious ? 1 : 0.4
                            onActivated: Services.MediaX.previous()
                        }
                        Components.RoundButton {
                            size: 44; on: true; name: Services.MediaX.playing ? "Pause" : "Lecture"
                            icon: Services.MediaX.playing ? "󰏤" : "󰐊"
                            onActivated: Services.MediaX.playPause()
                        }
                        Components.RoundButton {
                            size: 32; icon: "󰒭"; name: "Suivant"
                            anchors.verticalCenter: parent.verticalCenter
                            opacity: Services.MediaX.canGoNext ? 1 : 0.4
                            onActivated: Services.MediaX.next()
                        }
                    }
                }

                Item {
                    visible: Services.MediaX.length > 0
                    width: parent.width; height: 14
                    Text { id: tPos; anchors.verticalCenter: parent.verticalCenter; text: media.fmt(Services.MediaX.position); color: Services.Theme.textDim; font.pixelSize: 11; font.weight: Font.Bold }
                    Text { id: tLen; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: media.fmt(Services.MediaX.length); color: Services.Theme.textDim; font.pixelSize: 11; font.weight: Font.Bold }
                    Rectangle {
                        anchors.left: tPos.right; anchors.leftMargin: 10
                        anchors.right: tLen.left; anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        height: 5; radius: 2.5
                        color: Services.Theme.bgAlt
                        Rectangle {
                            width: Services.MediaX.length > 0 ? parent.width * Math.min(1, Services.MediaX.position / Services.MediaX.length) : 0
                            height: parent.height; radius: 2.5
                            color: Services.Theme.popupAccent
                            Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.Linear } }
                        }
                        // clic = aller à cet endroit du morceau
                        MouseArea {
                            anchors.fill: parent; anchors.margins: -8
                            enabled: Services.MediaX.canSeek && Services.MediaX.length > 0
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: (m) => Services.MediaX.seek(Services.MediaX.length * Math.max(0, Math.min(1, (m.x - 8) / (width - 16))))
                        }
                    }
                }

                // spectre réel, alimenté par cava (voir Services.Visualizer)
                Row {
                    id: visualizer
                    visible: Services.Visualizer.available
                    width: parent.width
                    height: 28
                    spacing: 3
                    Repeater {
                        model: 28
                        delegate: Rectangle {
                            required property int index
                            readonly property real level: index < Services.Visualizer.levels.length ? Services.Visualizer.levels[index] : 0
                            width: (visualizer.width - 27 * 3) / 28
                            radius: width / 2
                            anchors.bottom: parent.bottom
                            gradient: Gradient {
                                GradientStop { position: 0; color: Services.Theme.accent2 }
                                GradientStop { position: 0.5; color: Services.Theme.popupAccent }
                                GradientStop { position: 1; color: Services.Theme.accent3 }
                            }
                            opacity: 0.35 + 0.65 * Math.min(1, level)
                            height: Math.max(3, level * 28)
                            Behavior on height { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
                        }
                    }
                }
            }
        }

        // --- Volume par application ---
        Components.GlassTile {
            visible: Services.Audio.appStreams.length > 0
            width: parent.width
            height: appsCol.implicitHeight + 28
            radius: Services.Theme.radius
            Column {
                id: appsCol
                anchors.left: parent.left; anchors.right: parent.right
                anchors.top: parent.top; anchors.margins: 14
                spacing: 10
                Text { text: "Applications"; color: Services.Theme.textDim; font.pixelSize: 12; font.weight: Font.Bold }
                Repeater {
                    model: Services.Audio.appStreams
                    delegate: Item {
                        id: app
                        required property var modelData
                        readonly property bool muted: modelData.audio?.muted ?? false
                        readonly property real vol: modelData.audio?.volume ?? 0
                        width: appsCol.width; height: 24
                        Text {
                            id: appMute
                            anchors.verticalCenter: parent.verticalCenter
                            text: app.muted ? "󰝟" : "󰕾"
                            font.pixelSize: 16
                            color: app.muted ? Services.Theme.textDim : Services.Theme.popupAccent
                            MouseArea {
                                anchors.fill: parent; anchors.margins: -5
                                cursorShape: Qt.PointingHandCursor
                                onClicked: if (app.modelData.audio) app.modelData.audio.muted = !app.muted
                            }
                        }
                        Text {
                            id: appName
                            anchors.left: appMute.right; anchors.leftMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            width: 110
                            text: Services.Audio.streamLabel(app.modelData)
                            color: app.muted ? Services.Theme.textDim : Services.Theme.text
                            font.pixelSize: 12; elide: Text.ElideRight
                        }
                        Components.FlatSlider {
                            anchors.left: appName.right; anchors.leftMargin: 10
                            anchors.right: appVal.left; anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            value: app.vol
                            tint: app.muted ? Services.Theme.textDim : Services.Theme.popupAccent
                            onMoved: (v) => { if (app.modelData.audio) app.modelData.audio.volume = v; }
                        }
                        Text {
                            id: appVal
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: 38; horizontalAlignment: Text.AlignRight
                            text: Math.round(app.vol * 100) + "%"
                            color: Services.Theme.text
                            font.pixelSize: 12; font.weight: Font.Bold
                        }
                    }
                }
            }
        }

        // --- Micro ---
        Components.AudioCard {
            width: parent.width
            title: "Micro"
            icon: "󰍬"; iconMuted: "󰍭"
            tint: Services.Theme.popupAccent
            muted: Services.Audio.micMuted
            volume: Services.Audio.micVolume
            deviceName: Services.Audio.source ? Services.Audio.deviceLabel(Services.Audio.source) : "Aucune entrée"
            devices: Services.Audio.availableSources
            currentId: Services.Audio.source ? Services.Audio.source.id : undefined
            onVolumeRequested: (v) => Services.Audio.setMicVolume(v)
            onMuteToggled: Services.Audio.toggleMicMute()
            onDevicePicked: (d) => Services.Audio.setDefaultSource(d)
        }
    }
}
