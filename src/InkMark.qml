import QtQuick

// The one shape Vigil draws with: a small diamond, open or inked in.
// It sits beside words, never instead of them.
Item {
    id: mark
    property bool filled: false
    property color tone: theme.accent
    property real size: Math.round(Style.base * 0.38)
    implicitWidth: Math.ceil(size * 1.42)
    implicitHeight: implicitWidth

    Rectangle {
        anchors.centerIn: parent
        width: mark.size
        height: mark.size
        rotation: 45
        antialiasing: true
        color: mark.filled ? mark.tone : "transparent"
        border.width: 1
        border.color: mark.tone
    }
}
