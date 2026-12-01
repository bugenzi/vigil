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
    readonly property int gapBelow: kind === "tool" || kind === "thinking" ? 6 : Style.gap + 6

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
            implicitHeight: userCol.implicitHeight + 24
            radius: Math.min(10, Math.max(4, theme.radius))
            color: Style.tint(theme.accent, 0.10)
            border.color: Style.tint(theme.accent, 0.30)
            Column {
                id: userCol
                x: 16
                y: 12
                width: parent.width - 32
                spacing: 4
                SpeakerLabel { text: qsTr("You") }
                BodyText {
                    width: parent.width
                    text: row.body
                }
            }
        }
    }

    Component {
        id: assistantView
        Item {
            implicitHeight: asstCol.implicitHeight + 8
            HoverHandler { id: asstHover }
            Column {
                id: asstCol
                x: 4
                y: 4
                width: parent.width - 8
                spacing: 4
                RowLayout {
                    width: parent.width
                    SpeakerLabel { text: qsTr("Claude") }
                    Item { Layout.fillWidth: true }
                    QuietButton {
                        compact: true
                        text: qsTr("Copy")
                        opacity: asstHover.hovered ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 120 } }
                        onClicked: {
                            launcher.copy(row.body);
                            win.toast(qsTr("Copied"));
                        }
                    }
                }
                BodyText {
                    width: parent.width
                    text: row.body
                    textFormat: Text.MarkdownText
                    onLinkActivated: link => Qt.openUrlExternally(link)
                }
            }
        }
    }

    Component {
        id: thinkingView
        Column {
            property bool open: false
            spacing: 4
            Text {
                text: (parent.open ? "▾  " : "▸  ") + qsTr("Thinking…")
                color: Style.faint
                font.family: Style.uiFont
                font.pixelSize: Style.small
                font.letterSpacing: Style.letterSpacing
                leftPadding: 4
                topPadding: 4
                bottomPadding: 4
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: parent.parent.open = !parent.parent.open
                }
            }
            BodyText {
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
