import QtQuick
import qs.services as Services
import qs.ui
Column {
    id: root
    property date date: new Date()
    spacing: 8

    // mois affiché, navigable indépendamment de "aujourd'hui"
    property int viewYear: date.getFullYear()
    property int viewMonth: date.getMonth()

    readonly property int today: date.getDate()
    readonly property bool viewingCurrentMonth: viewYear === date.getFullYear() && viewMonth === date.getMonth()

    readonly property date firstOfMonth: new Date(viewYear, viewMonth, 1)
    readonly property int startOffset: (firstOfMonth.getDay() + 6) % 7   // lundi=0

    function prevMonth() {
        if (viewMonth === 0) { viewMonth = 11; viewYear--; } else { viewMonth--; }
    }
    function nextMonth() {
        if (viewMonth === 11) { viewMonth = 0; viewYear++; } else { viewMonth++; }
    }

    readonly property var monthNames: ["Janvier","Février","Mars","Avril","Mai","Juin","Juillet","Août","Septembre","Octobre","Novembre","Décembre"]

    Item {
        width: parent.width
        height: 22
        Text {
            anchors.left: parent.left
            text: root.monthNames[root.viewMonth] + " " + root.viewYear
            color: Services.Theme.text
            font.pixelSize: 13
            font.weight: Font.Bold
            anchors.verticalCenter: parent.verticalCenter
        }
        Row {
            spacing: 4
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            Rectangle {
                width: 22; height: 22; radius: Services.Theme.radiusS
                color: prevArea.containsMouse ? Services.Theme.surfaceHi : "transparent"
                Text { anchors.centerIn: parent; text: "‹"; color: Services.Theme.textDim; font.pixelSize: 13; font.weight: Font.Bold }
                MouseArea { id: prevArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.prevMonth() }
            }
            Rectangle {
                visible: !root.viewingCurrentMonth
                width: 22; height: 22; radius: Services.Theme.radiusS
                color: todayArea.containsMouse ? Services.Theme.surfaceHi : "transparent"
                Text { anchors.centerIn: parent; text: "•"; color: Services.Theme.popupAccent; font.pixelSize: 13 }
                MouseArea { id: todayArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.viewYear = root.date.getFullYear(); root.viewMonth = root.date.getMonth(); } }
            }
            Rectangle {
                width: 22; height: 22; radius: Services.Theme.radiusS
                color: nextArea.containsMouse ? Services.Theme.surfaceHi : "transparent"
                Text { anchors.centerIn: parent; text: "›"; color: Services.Theme.textDim; font.pixelSize: 13; font.weight: Font.Bold }
                MouseArea { id: nextArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.nextMonth() }
            }
        }
    }

    Row {
        spacing: 0
        width: parent.width
        Repeater {
            model: ["L","M","M","J","V","S","D"]
            delegate: Text {
                width: root.width / 7
                horizontalAlignment: Text.AlignHCenter
                text: modelData
                color: Services.Theme.textDim
                font.pixelSize: 11; font.weight: Font.Bold
            }
        }
    }

    // toujours 6 semaines : la hauteur ne saute pas d'un mois à l'autre
    Grid {
        columns: 7
        width: parent.width

        Repeater {
            model: 42
            delegate: Item {
                id: cell
                required property int index
                readonly property date d: new Date(root.viewYear, root.viewMonth, index - root.startOffset + 1)
                readonly property bool inMonth: d.getMonth() === root.viewMonth
                readonly property bool isToday: inMonth && root.viewingCurrentMonth && d.getDate() === root.today
                width: root.width / 7; height: 27
                Rectangle {
                    anchors.centerIn: parent
                    width: 26; height: 26; radius: 13
                    color: cell.isToday ? Services.Theme.popupAccent : "transparent"
                }
                Text {
                    anchors.centerIn: parent
                    text: cell.d.getDate()
                    font.pixelSize: 12
                    font.weight: cell.isToday ? Font.Bold : Font.Medium
                    color: cell.isToday ? Services.Theme.bg : cell.index % 7 > 4 ? Services.Theme.textDim : Services.Theme.text
                    opacity: cell.inMonth ? 1 : 0.3
                }
            }
        }
    }
}
