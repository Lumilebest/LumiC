import QtQuick
import qs.services as Services
import qs.ui
Row {
    spacing: 10
    readonly property bool shown: Services.Weather.tempC !== "--"
    Text { text: Services.Weather.icon; font.pixelSize: 24; color: Services.Theme.text; anchors.verticalCenter: parent.verticalCenter }
    Text {
        text: Services.Weather.tempC + "°C  " + Services.Weather.condition
        color: Services.Theme.text
        font.pixelSize: 17
        anchors.verticalCenter: parent.verticalCenter
    }
}
