import QtQuick

// A small word badge ("new", "Edit", "Claude"). Never colour alone: the word
// always says what the colour means.
Rectangle {
    property alias text: word.text
    property color tone: Style.dim
    property bool filled: false
    implicitWidth: word.implicitWidth + (filled ? 12 : 0)
    implicitHeight: word.implicitHeight + 2
    radius: Math.min(4, theme.radius)
    // Just the word in its tone; the word carries the meaning.
    color: filled ? tone : "transparent"
    Text {
        id: word
        anchors.centerIn: parent
        color: parent.filled ? Style.window : parent.tone
        font.family: Style.uiFont
        font.pixelSize: Style.small
        font.weight: Font.Medium
        font.letterSpacing: Style.letterSpacing
    }
}
