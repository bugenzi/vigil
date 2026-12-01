import QtQuick

// A row of choices where exactly one is on: the chosen one is filled with
// the accent and bold, the others are plain. Each segment sizes to its word.
Rectangle {
    id: seg
    property var options: []      // [{ key, label }]
    property string current: ""
    property bool stretch: false   // segments share the full width
    property bool big: false
    signal picked(string key)

    readonly property int segHeight: big ? Style.rowHeight : Math.max(32, Math.round(Style.base * 2))
    implicitHeight: segHeight + 6
    implicitWidth: segRow.implicitWidth + 6
    radius: Math.min(8, theme.radius)
    color: Style.raised
    border.color: Style.line

    Row {
        id: segRow
        x: 3
        y: 3
        Repeater {
            model: seg.options
            delegate: Rectangle {
                id: piece
                required property var modelData
                readonly property bool on: seg.current === modelData.key
                width: seg.stretch ? (seg.width - 6) / seg.options.length : label.implicitWidth + 28
                height: seg.segHeight
                radius: Math.min(6, theme.radius)
                color: on ? theme.accent : (pieceMouse.containsMouse ? Style.hover : "transparent")
                Behavior on color { ColorAnimation { duration: 120 } }
                Text {
                    id: label
                    anchors.centerIn: parent
                    text: piece.modelData.label
                    color: piece.on ? theme.accentForeground : Style.text
                    font.family: Style.uiFont
                    font.pixelSize: seg.big ? Style.base : Style.small
                    font.weight: piece.on ? Font.Bold : Font.Normal
                    font.letterSpacing: Style.letterSpacing
                }
                MouseArea {
                    id: pieceMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: seg.picked(piece.modelData.key)
                }
            }
        }
    }
}
