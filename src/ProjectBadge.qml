import QtQuick

// A project's monogram ("SA" for shop-app) on a square in the project's
// own colour. The same badge sits in the chat list and on board cards, so
// a chat can be matched to its project at a glance. The name is always
// beside it; the colour only helps.
Rectangle {
    id: badge
    property string monogram: "?"
    property int hue: 0
    property int size: Math.round(Style.base * 1.9)
    readonly property color tone: Style.projectTone(hue)

    implicitWidth: size
    implicitHeight: size
    radius: Math.min(Style.radiusSmall, Math.round(size / 4))
    color: Qt.tint(Style.panel, Style.tint(tone, 0.24))
    border.width: 1
    border.color: Style.tint(tone, 0.75)

    Text {
        anchors.centerIn: parent
        text: badge.monogram
        color: Qt.tint(Style.text, Style.tint(badge.tone, 0.45))
        font.family: Style.uiFont
        font.pixelSize: Math.round(badge.size * (badge.monogram.length > 1 ? 0.42 : 0.5))
        font.weight: Font.Bold
        font.letterSpacing: badge.monogram.length > 1 ? 0.6 : 0
    }
}
