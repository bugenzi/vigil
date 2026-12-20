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
    // Claude's last reply in a finished turn: what the turn changed.
    property var changes: ({})
    // Pictures in this row (paths), shown as thumbnails.
    property var images: []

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
        Item {
            implicitHeight: userCol.implicitHeight + 12
            // Your words hang from one straight line, like a margin rule;
            // no box around them.
            Rectangle {
                x: 0
                y: 6
                width: 1
                height: parent.height - 12
                color: theme.accent
            }
            Column {
                id: userCol
                x: 16
                y: 6
                width: parent.width - 20
                spacing: 2
                // In a helper agent's log the first "user" message is the
                // task the main chat gave it, not something you wrote.
                SpeakerLabel { text: transcript.isAgent ? qsTr("Task from the main chat") : qsTr("You") }
                SelectableText {
                    width: parent.width
                    text: row.body
                }
                ImageStrip {
                    width: parent.width
                    topPadding: 4
                    paths: row.images
                    onOpened: path => win.showImage(path)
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
                    // An open diamond marks Claude's words: one small,
                    // exact shape, the way a tattoo is a single line.
                    Rectangle {
                        id: mark
                        anchors.verticalCenter: parent.verticalCenter
                        x: 2
                        width: 7
                        height: 7
                        rotation: 45
                        color: "transparent"
                        border.width: 1
                        border.color: theme.accent
                        antialiasing: true
                    }
                    SpeakerLabel {
                        id: nameLabel
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: mark.right
                        anchors.leftMargin: 10
                        text: qsTr("Claude")
                    }
                    QuietButton {
                        id: copyButton
                        property bool copied: false
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        compact: true
                        implicitWidth: implicitHeight
                        Accessible.name: qsTr("Copy")
                        // Two offset squares, drawn in line like the marks;
                        // a check for a moment once copied.
                        contentItem: Item {
                            Rectangle {
                                visible: !copyButton.copied
                                x: Math.round(parent.width / 2 - 3)
                                y: Math.round(parent.height / 2 - 6)
                                width: 9
                                height: 9
                                color: "transparent"
                                border.width: 1
                                border.color: copyButton.labelColor
                            }
                            Rectangle {
                                visible: !copyButton.copied
                                x: Math.round(parent.width / 2 - 6)
                                y: Math.round(parent.height / 2 - 3)
                                width: 9
                                height: 9
                                color: Style.window
                                border.width: 1
                                border.color: copyButton.labelColor
                            }
                            Text {
                                visible: copyButton.copied
                                anchors.centerIn: parent
                                text: "✓"
                                color: Style.text
                                font.pixelSize: Style.small
                            }
                        }
                        opacity: asstHover.hovered || hovered || copied || visualFocus ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Style.fast } }
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Copy the whole reply. Or select any part with the mouse.")
                        Timer {
                            id: copiedTimer
                            interval: 1400
                            onTriggered: copyButton.copied = false
                        }
                        onClicked: {
                            launcher.copy(row.body);
                            copied = true;
                            copiedTimer.restart();
                        }
                    }
                }
                MarkdownView {
                    width: parent.width
                    markdown: row.body
                }
                ImageStrip {
                    width: parent.width
                    topPadding: 4
                    paths: row.images
                    onOpened: path => win.showImage(path)
                }
                // A quiet note under the reply, set off by a thin line.
                Item {
                    visible: changeNote.visible
                    width: parent.width
                    height: changeNote.implicitHeight + Style.gap * 2
                    Rectangle {
                        x: 0
                        y: Style.gap
                        width: 1
                        height: parent.height - Style.gap * 1.5
                        color: Style.line
                    }
                    WhatChanged {
                        id: changeNote
                        x: 14
                        y: Style.gap
                        width: parent.width - 14
                        changes: row.changes
                        onFileClicked: path => win.showFile(path)
                    }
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
        // What the tool saw or made, as pictures, right under it: a
        // screenshot shows up the moment its result lands.
        Item {
            implicitHeight: stepCard.implicitHeight + (stepPictures.visible ? stepPictures.implicitHeight + 4 : 0)
            ToolCard {
                id: stepCard
                width: parent.width
                tool: row.tool
                summary: row.summary
                filePath: row.filePath
                oldText: row.oldText
                newText: row.newText
                result: row.result
                isError: row.isError
                done: row.done
            }
            ImageStrip {
                id: stepPictures
                y: stepCard.implicitHeight + 4
                width: parent.width
                leftPadding: 12
                paths: row.images
                onOpened: path => win.showImage(path)
            }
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
