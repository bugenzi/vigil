import QtQuick

// A row of choices where exactly one is on. The chosen one is in brighter
// medium-weight text with a short accent line under its word, so it never
// rests on colour alone. No frame and no raised surface: words and a line. Each segment sizes to its
// word unless `stretch` shares the width.
Rectangle {
    id: seg
    property var options: []      // [{ key, label }]
    property string current: ""
    property bool stretch: false   // segments share the full width
    property bool big: false
    signal picked(string key)

    readonly property int segHeight: big ? Style.buttonHeight + 4 : Style.buttonHeight
    implicitHeight: segHeight + 4
    implicitWidth: segRow.implicitWidth + 4
    color: "transparent"

    Row {
        id: segRow
        x: 2
        y: 2
        Repeater {
            model: seg.options
            delegate: Rectangle {
                id: piece
                required property var modelData
                readonly property bool on: seg.current === modelData.key
                width: seg.stretch ? (seg.width - 4) / seg.options.length : label.implicitWidth + 24
                height: seg.segHeight
                radius: Style.radiusSmall
                color: "transparent"
                Behavior on color { ColorAnimation { duration: Style.fast } }
                Text {
                    id: label
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -1
                    text: piece.modelData.label
                    color: piece.on ? Style.text : (pieceMouse.containsMouse ? Style.text : Style.dim)
                    font.family: Style.uiFont
                    font.pixelSize: seg.big ? Style.base : Style.small
                    font.weight: piece.on ? Font.Medium : Font.Normal
                    font.letterSpacing: Style.letterSpacing
                    Behavior on color { ColorAnimation { duration: Style.fast } }
                }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 3
                    width: piece.on ? Math.min(label.implicitWidth, 28) : 0
                    height: 2
                    radius: 1
                    color: theme.accent
                    Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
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
