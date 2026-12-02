import QtQuick

// Claude at work: the same diamond that marks its replies, drawn as a
// shape (not a font glyph, which renders unevenly), filling from its
// centre and emptying again in a few calm steps.
Item {
    id: ink
    property bool running: true
    property int step: 0
    // Inner fill as a share of the diamond: empty, a seed, half, full.
    readonly property var fills: [0, 0.35, 0.7, 1, 0.7, 0.35]
    readonly property int size: Math.round(Style.base * 0.6)

    implicitWidth: size * 1.6
    implicitHeight: size * 1.6

    Rectangle {
        id: outline
        anchors.centerIn: parent
        width: ink.size
        height: ink.size
        rotation: 45
        color: "transparent"
        border.width: 1
        border.color: theme.accent
        antialiasing: true
        Rectangle {
            anchors.centerIn: parent
            width: parent.width * ink.fills[ink.step]
            height: width
            color: theme.accent
            antialiasing: true
        }
    }

    Timer {
        interval: 200
        repeat: true
        running: ink.running && ink.visible
        onTriggered: ink.step = (ink.step + 1) % ink.fills.length
    }
}
