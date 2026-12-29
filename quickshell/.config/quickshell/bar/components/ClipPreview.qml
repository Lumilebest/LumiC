import QtQuick
import Quickshell.Io
import qs.services as Services
import qs.ui
// Contenu d'une ligne du presse-papiers : texte, ou miniature + dimensions
// pour une image. À n'utiliser que dans une ListView : la miniature est
// décodée à la création de la ligne, donc seulement si elle est visible.
Item {
    id: root
    property var entry: null
    property color textColor: Services.Theme.text
    // cliphist : "[[ binary data 1.2 MiB png 1920x1080 ]]"
    readonly property var img: (entry?.preview ?? "").match(/^\[\[ binary data (.+?) (\w+) (\d+)x(\d+) \]\]$/)
    readonly property string imgId: img ? entry.id : ""
    implicitHeight: 32

    onImgIdChanged: _load()
    Component.onCompleted: _load()
    property string _decodingId: ""
    function _load() {
        thumb.source = "";
        if (!imgId || decode.running) return;
        _decodingId = imgId;
        decode.command = ["sh", "-c", Services.Clipboard.thumbScript, "sh", imgId];
        decode.running = true;
    }
    Process {
        id: decode
        stdout: StdioCollector {
            onStreamFinished: {
                const p = this.text.trim();
                if (p && p.endsWith("/" + root.imgId)) thumb.source = "file://" + p;
            }
        }
        // ligne réutilisée entre-temps : décoder la nouvelle. Un échec sur la
        // même image n'est pas relancé (sinon boucle de processus sans fin).
        onExited: if (root.imgId && root.imgId !== root._decodingId) Qt.callLater(root._load)
    }

    Rectangle {
        id: frame
        visible: root.img !== null
        anchors.verticalCenter: parent.verticalCenter
        width: 52; height: 32; radius: Services.Theme.radiusS
        color: Services.Theme.bgAlt
        clip: true
        Image {
            id: thumb
            anchors.fill: parent; anchors.margins: 1
            fillMode: Image.PreserveAspectFit
            sourceSize: Qt.size(156, 96)
            asynchronous: true
            cache: false
        }
    }
    Text {
        anchors.left: frame.visible ? frame.right : parent.left
        anchors.leftMargin: frame.visible ? 10 : 0
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: root.img ? "Image · " + root.img[3] + "×" + root.img[4] + " · " + root.img[1] : (root.entry?.preview ?? "")
        textFormat: Text.PlainText
        color: root.textColor
        font.pixelSize: 12
        elide: Text.ElideRight
    }
}
