import QtQuick
import Quickshell
import qs.services as Services
import qs.ui
Column {
    id: root
    spacing: 4
    // secondes seulement si le format les affiche (config/lock.json)
    SystemClock {
        id: clock
        precision: Services.LockConfig.timeFormat.indexOf("s") >= 0 ? SystemClock.Seconds : SystemClock.Minutes
    }
    readonly property date now: clock.date

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        text: Qt.formatTime(root.now, Services.LockConfig.timeFormat)
        color: Services.Theme.text
        font.pixelSize: Services.LockConfig.clockSize
        font.bold: true
    }
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        // Qt.formatDate écrit toujours en anglais
        text: Qt.locale("fr_FR").toString(root.now, Services.LockConfig.dateFormat)
        color: Services.Theme.textDim
        font.pixelSize: 20
    }
}
