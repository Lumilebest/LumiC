import QtQuick
import qs.services as Services
import qs.ui
// Affiche seulement le NOMBRE de notifications (pas leur contenu) :
// rien de privé n'est lisible sur un écran verrouillé.
Text {
    readonly property int count: Services.NotificationsX.history.length
    readonly property bool shown: count > 0
    text: "󰂚 " + count + (count > 1 ? " notifications" : " notification")
    color: Services.Theme.textDim
    font.pixelSize: 15
}
