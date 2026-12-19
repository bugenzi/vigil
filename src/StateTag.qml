import QtQuick

// A chat's state as a mark and a word, so it never rests on colour:
//   ◆ Your turn / ◆ Needs your OK   filled diamond, accent
//   (inking star) Working           Claude's own spinner
//   ✓ Done                          a tick, quiet
// Idle shows nothing; the time beside it says enough.
Row {
    id: tag
    property string chatState: "idle"
    property int pixelSize: Style.small
    readonly property bool needsYou: Style.needsYou(chatState)
    spacing: 6
    visible: Style.chatStateWord(chatState) !== ""

    InkMark {
        visible: tag.needsYou
        filled: true
        tone: theme.attention
        size: Math.round(tag.pixelSize * 0.5)
        anchors.verticalCenter: parent.verticalCenter
    }
    InkSpinner {
        visible: tag.chatState === "working"
        running: visible && !Style.settings.reduceMotion
        size: Math.round(tag.pixelSize * 0.8)
        color: Style.text
        anchors.verticalCenter: parent.verticalCenter
    }
    Text {
        visible: tag.chatState === "done"
        text: "✓"
        color: Style.dim
        font.pixelSize: tag.pixelSize
        anchors.verticalCenter: parent.verticalCenter
    }
    Text {
        text: Style.chatStateWord(tag.chatState)
        color: tag.needsYou ? theme.attention : tag.chatState === "working" ? Style.text : Style.dim
        font.family: Style.uiFont
        font.pixelSize: tag.pixelSize
        font.weight: tag.needsYou ? Font.DemiBold : Font.Normal
        font.letterSpacing: Style.letterSpacing
        anchors.verticalCenter: parent.verticalCenter
    }
}
