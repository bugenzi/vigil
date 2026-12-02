import QtQuick

// Claude at work, drawn the way a print shop would: one block of ink that
// steps through its dither densities, ░ ▒ ▓ █, instead of a smooth spinner.
Text {
    id: ink
    property bool running: true
    property int step: 0
    readonly property var frames: ["░", "▒", "▓", "█", "▓", "▒"]

    text: frames[step]
    color: theme.accent
    font.family: Style.codeFont
    font.pixelSize: Style.base
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter

    Timer {
        interval: 120
        repeat: true
        running: ink.running && ink.visible
        onTriggered: ink.step = (ink.step + 1) % ink.frames.length
    }
}
