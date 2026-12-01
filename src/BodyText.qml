import QtQuick

// Plain readable text: the reading font, comfortable line height, a little
// letter spacing, left aligned, wrapping at words.
Text {
    property bool code: false
    color: Style.text
    font.family: code ? Style.codeFont : Style.uiFont
    font.pixelSize: code ? Style.code : Style.base
    font.letterSpacing: code ? 0 : Style.letterSpacing
    lineHeight: Style.lineHeight
    wrapMode: Text.Wrap
    horizontalAlignment: Text.AlignLeft
    textFormat: Text.PlainText
}
