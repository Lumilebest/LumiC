import QtQuick
import qs.services as Services
import qs.ui
Text {
    readonly property bool shown: Services.BatteryX.hasBattery
    text: (Services.BatteryX.charging ? "󰂄 " : "󰁹 ") + Math.round(Services.BatteryX.percentage) + "%"
    color: Services.BatteryX.percentage < 20 && !Services.BatteryX.charging
           ? Services.Theme.danger : Services.Theme.textDim
    font.pixelSize: 16
    Behavior on color { ColorAnimation { duration: 220; easing.type: Easing.OutCubic } }
}
