import QtQuick

// One diff line. Removed and added lines carry a mark (− / +), a tinted
// background, and a strong bar on the left, so colour is never the only cue.
Rectangle {
    id: line
    property string kind: "context"
    property string text: ""
    property int oldLine: -1
    property int newLine: -1
    property bool showNumbers: true
    property bool wrap: true
    property bool current: false
    property bool focusRing: false
    property int numberWidth: Math.round(Style.code * 0.62 * 5)

    readonly property bool removed: kind === "removed"
    readonly property bool added: kind === "added"

    implicitHeight: Math.max(Math.round(Style.code * 1.45), lineText.implicitHeight + 2)
    implicitWidth: lineText.x + lineText.implicitWidth + 12
    color: removed ? Style.removedBg : added ? Style.addedBg : "transparent"

    Rectangle {
        anchors.fill: parent
        color: Style.tint(theme.accent, 0.12)
        visible: line.current
    }

    Rectangle {
        width: 2
        height: parent.height
        color: line.removed ? Style.removedBar : Style.addedBar
        visible: line.removed || line.added
    }

    Row {
        id: gutter
        x: 8
        height: parent.height
        spacing: 0
        Text {
            visible: line.showNumbers
            width: line.numberWidth
            height: parent.height
            text: line.oldLine > 0 ? line.oldLine : ""
            color: Style.faint
            horizontalAlignment: Text.AlignRight
            verticalAlignment: Text.AlignTop
            topPadding: 1
            font.family: Style.codeFont
            font.pixelSize: Style.code
        }
        Text {
            visible: line.showNumbers
            width: line.numberWidth + 6
            height: parent.height
            text: line.newLine > 0 ? line.newLine : ""
            color: Style.faint
            horizontalAlignment: Text.AlignRight
            verticalAlignment: Text.AlignTop
            topPadding: 1
            font.family: Style.codeFont
            font.pixelSize: Style.code
        }
        Text {
            width: Math.round(Style.code * 1.8)
            height: parent.height
            text: line.removed ? "−" : line.added ? "+" : ""
            color: line.removed ? Style.removedBar : Style.addedBar
            horizontalAlignment: Text.AlignHCenter
            topPadding: 1
            font.family: Style.codeFont
            font.pixelSize: Style.code
            font.weight: Font.Bold
        }
    }

    Text {
        id: lineText
        x: gutter.x + gutter.width
        width: line.wrap ? line.width - x - 8 : implicitWidth
        topPadding: 1
        text: line.text
        textFormat: Text.PlainText
        color: Style.text
        wrapMode: line.wrap ? Text.Wrap : Text.NoWrap
        font.family: Style.codeFont
        font.pixelSize: Style.code
        lineHeight: 1.25
    }

    Rectangle {
        anchors.fill: parent
        color: "transparent"
        border.width: 2
        border.color: theme.accent
        visible: line.current && line.focusRing
    }
}
