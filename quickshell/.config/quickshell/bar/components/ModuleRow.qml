import QtQuick
import qs.services as Services
import qs.ui
// Rangée de modules de la barre, chargés un par un (services/Parts.qml) :
// un module cassé laisse une icône d'alerte, les autres s'affichent.
Row {
    id: root
    property var modules: []         // noms de fichiers de modules/bar, sans .qml
    spacing: 2

    Component.onCompleted: {
        for (const name of root.modules)
            if (!Services.Parts.create("modules/bar/" + name + ".qml", root)) alert.createObject(root);
    }
    Component {
        id: alert
        Text {
            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
            leftPadding: 6; rightPadding: 6
            text: "󰀦"
            color: Services.Theme.warning
            font.pixelSize: 15
        }
    }
}
