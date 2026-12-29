import QtQuick
import "."

// Champ de saisie en pilule du verrou. secret : points à la place du texte.
Item {
    id: root

    property alias text: input.text
    property alias readOnly: input.readOnly
    property bool secret: false
    property string placeholder: ""
    property color edge: Theme.accent
    signal accepted()
    signal edited()

    function grab() { input.forceActiveFocus(); }

    width: Theme.num("inputWidth", 340, 160, 1200)
    height: Theme.num("inputHeight", 56, 30, 200)

    Rectangle {
        anchors.fill: parent
        radius: Math.min(height / 2, Theme.num("inputRadius", 28, 0, 100))
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.alpha(Theme.surfaceHi, 0.78) }
            GradientStop { position: 1; color: Theme.alpha(Theme.surface, 0.82) }
        }
        border.width: 2
        border.color: input.activeFocus ? root.edge : Theme.alpha(root.edge, 0.45)
        Behavior on border.color { enabled: Theme.animations; ColorAnimation { duration: 180 } }
    }

    Label {
        anchors.centerIn: parent
        visible: input.text === ""
        text: root.placeholder
        color: Theme.textDim
        font.pixelSize: 15
    }
    Row {
        anchors.centerIn: parent
        visible: root.secret
        spacing: 8
        Repeater {
            model: root.secret ? Math.min(input.text.length, 16) : 0
            Rectangle { width: 10; height: 10; radius: 5; color: Theme.accent }
        }
    }

    TextInput {
        id: input
        anchors { fill: parent; leftMargin: 24; rightMargin: 24 }
        opacity: root.secret ? 0 : 1    // les points dessinés remplacent le texte
        echoMode: root.secret ? TextInput.Password : TextInput.Normal
        horizontalAlignment: TextInput.AlignHCenter
        verticalAlignment: TextInput.AlignVCenter
        clip: true
        color: Theme.text
        selectionColor: Theme.accent
        font.family: Theme.font
        font.pixelSize: 15
        activeFocusOnTab: true
        onTextChanged: root.edited()
        onAccepted: root.accepted()
        Keys.onEscapePressed: text = ""
    }
}
