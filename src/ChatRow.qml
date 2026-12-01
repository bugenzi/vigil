import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// One row of a chat: something you wrote, Claude's answer, Claude thinking,
// a tool Claude used, or a short notice.
Item {
    id: row
    property int rowIndex: 0
    property string kind: ""
    property string body: ""
    property string tool: ""
    property string summary: ""
    property string filePath: ""
    property string oldText: ""
    property string newText: ""
    property string result: ""
    property bool isError: false
    property bool done: false

    height: loader.item ? loader.item.implicitHeight + gapBelow : 0
    // More air before a new speaker, less between tool steps.
    readonly property int gapBelow: kind === "tool" || kind === "thinking" ? 4 : Style.gap + 4

    Loader {
        id: loader
        width: parent.width
        sourceComponent: row.kind === "user" ? userView
                       : row.kind === "assistant" ? assistantView
                       : row.kind === "thinking" ? thinkingView
                       : row.kind === "tool" ? toolView
                       : noticeView
    }

    Component {
        id: userView
        Rectangle {
            implicitHeight: userCol.implicitHeight + 14
            radius: Style.radius
            color: Style.raised
            border.color: Style.hairline
            // A thin accent edge marks your own words, beside the "You" label.
            Rectangle {
                x: 0
                y: Style.radiusSmall
                width: 2
                height: parent.height - 2 * Style.radiusSmall
                radius: 1
                color: Style.tint(theme.accent, 0.85)
            }
            Column {
                id: userCol
                x: 12
                y: 7
                width: parent.width - 24
                spacing: 2
                // In a helper agent's log the first "user" message is the
                // task the main chat gave it, not something you wrote.
                SpeakerLabel { text: transcript.isAgent ? qsTr("Task from the main chat") : qsTr("You") }
                SelectableText {
                    width: parent.width
                    text: row.body
                }
            }
        }
    }

    Component {
        id: assistantView
        Item {
            implicitHeight: asstCol.implicitHeight + 4
            HoverHandler { id: asstHover }
            Column {
                id: asstCol
                x: 4
                y: 2
                width: parent.width - 8
                spacing: 2
                // The name and a Copy button share one line, so the button
                // never sits on top of the reply.
                Item {
                    width: parent.width
                    height: Math.max(nameLabel.implicitHeight, copyButton.implicitHeight)
                    SpeakerLabel {
                        id: nameLabel
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Claude")
                    }
                    QuietButton {
                        id: copyButton
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        compact: true
                        flat: true
                        text: qsTr("Copy")
                        opacity: asstHover.hovered || hovered ? 1 : 0.35
                        Behavior on opacity { NumberAnimation { duration: Style.fast } }
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Copy the whole reply. Or select any part with the mouse.")
                        onClicked: {
                            launcher.copy(row.body);
                            win.toast(qsTr("Copied"));
                        }
                    }
                }
                MarkdownView {
                    width: parent.width
                    markdown: row.body
                }
            }
        }
    }

    Component {
        id: thinkingView
        Column {
            property bool open: false
            spacing: 2
            Text {
                text: (parent.open ? "▾  " : "▸  ") + qsTr("Thinking…")
                color: Style.faint
                font.family: Style.uiFont
                font.pixelSize: Style.small
                font.letterSpacing: Style.letterSpacing
                leftPadding: 4
                topPadding: 2
                bottomPadding: 2
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: parent.parent.open = !parent.parent.open
                }
            }
            SelectableText {
                visible: parent.open
                width: parent.width
                leftPadding: 16
                color: Style.dim
                text: row.body
            }
        }
    }

    Component {
        id: toolView
        ToolCard {
            tool: row.tool
            summary: row.summary
            filePath: row.filePath
            oldText: row.oldText
            newText: row.newText
            result: row.result
            isError: row.isError
            done: row.done
        }
    }

    Component {
        id: noticeView
        BodyText {
            horizontalAlignment: Text.AlignHCenter
            color: Style.faint
            font.pixelSize: Style.small
            text: row.body
        }
    }
}
