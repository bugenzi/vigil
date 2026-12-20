import QtQuick
import QtQuick.Layouts

// A code block from a reply: its own quiet box, the language on the left of
// a slim header and a Copy button on the right, like the Claude app.
Rectangle {
    id: block
    property string lang: ""
    property string code: ""

    implicitHeight: header.height + body.implicitHeight + 12
    radius: Style.radius
    color: Style.window
    border.width: 1
    border.color: Style.hairline

    RowLayout {
        id: header
        x: 10
        width: parent.width - 16
        height: Style.buttonHeight + 4
        Text {
            text: block.lang || qsTr("code")
            color: Style.dim
            font.family: Style.codeFont
            font.pixelSize: Style.small
            Layout.fillWidth: true
        }
        QuietButton {
            compact: true
            flat: true
            text: qsTr("Copy")
            onClicked: {
                launcher.copy(block.code);
                win.toast(qsTr("Code copied"));
            }
        }
    }
    Rectangle {
        y: header.height
        width: parent.width
        height: 1
        color: Style.hairline
    }
    SelectableText {
        id: body
        x: 12
        y: header.height + 6
        width: parent.width - 24
        code: true
        // A light touch of colour (keywords, strings, numbers, quiet
        // italic comments) for languages Vigil knows; else plain.
        readonly property bool coloured: !Style.settings.lessColour && ink.knows(block.lang)
        textFormat: coloured ? TextEdit.RichText : TextEdit.PlainText
        text: coloured ? ink.highlight(block.code, block.lang, Style.codeColors) : block.code
    }
}
