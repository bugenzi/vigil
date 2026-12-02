import QtQuick

// A section heading as on an engraved plate: a few quiet words, then a
// hairline running to the edge.
Item {
    id: label
    property alias text: words.text
    property color tone: Style.faint
    implicitHeight: words.implicitHeight

    Text {
        id: words
        anchors.verticalCenter: parent.verticalCenter
        color: label.tone
        font.family: Style.uiFont
        font.pixelSize: Style.small
        font.weight: Font.Medium
        font.letterSpacing: Style.letterSpacing + 0.6
    }
    Rectangle {
        anchors.left: words.right
        anchors.leftMargin: Style.gap
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        height: 1
        color: Style.line
    }
}
