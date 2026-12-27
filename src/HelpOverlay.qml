import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Every shortcut on one calm page. `?` or Esc closes it.
Popup {
    id: help
    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(parent.width - 48, 620)
    height: Math.min(parent.height - 48, content.implicitHeight + 2 * padding)
    modal: true
    focus: true
    padding: 18
    Material.theme: Material.Dark
    Material.roundedScale: theme.radius
    Overlay.modal: Rectangle { color: "#b0080a0c" }
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    background: Rectangle {
        color: Style.panel
        radius: theme.radius
        border.color: Style.hairline
    }

    readonly property var groups: [
        { title: qsTr("Board"), keys: [
            ["J  K  ←  →", qsTr("Next or previous card")],
            ["↑  ↓", qsTr("Card above or below")],
            ["Enter", qsTr("Open the whole chat")],
            ["T", qsTr("Tell it: answer, or change its course")],
            ["S", qsTr("Stop it")],
            ["A", qsTr("Allow what it asks (Needs your OK)")],
            ["D", qsTr("Deny it. T denies and tells it what to do instead")],
            ["F",qsTr("Bring its terminal forward")],
            ["Esc", qsTr("Leave the box, or go back to the board")],
            ["Ctrl+H", qsTr("Board, or back to the open chat")],
            ["Ctrl+N", qsTr("New chat")],
            ["Ctrl+Shift+N", qsTr("Several chats at once, each with its own task")]
        ] },
        { title: qsTr("Anywhere"), keys: [
            ["?", qsTr("Show or hide this help")],
            ["Ctrl+1", qsTr("Go to the chat")],
            ["Ctrl+2", qsTr("Go to the graph, work log or git")],
            ["Tab", qsTr("Next pane")],
            ["Ctrl+B", qsTr("Show or hide the chat list")],
            ["Ctrl+K", qsTr("Search chats")],
            ["Alt+↑  Alt+↓", qsTr("Previous or next chat in the list")],
            ["Ctrl+L", qsTr("Write a message")],
            ["Ctrl+R", qsTr("Refresh")],
            ["Ctrl+=  Ctrl+−", qsTr("Bigger or smaller text")],
            ["Esc", qsTr("Close, or leave a text box")],
            ["Q", qsTr("Quit")]
        ] },
        { title: qsTr("Chat list"), keys: [
            ["J  K  ↑  ↓", qsTr("Next or previous row. A chat opens as you land on it")],
            ["Alt+↑  Alt+↓", qsTr("Previous or next chat, from anywhere")],
            ["Enter  Space", qsTr("Open the chat, or fold or unfold a project")],
            ["←  →", qsTr("Fold or unfold a project, or Earlier")],
            ["PgUp  PgDn", qsTr("Scroll a page")],
            ["Home  End", qsTr("Go to the top or the end")],
            [qsTr("Drag edge"), qsTr("Make the list wider or narrower")]
        ] },
        { title: qsTr("Chat"), keys: [
            ["J  K", qsTr("Scroll a little")],
            ["PgUp  PgDn", qsTr("Scroll a page")],
            ["Home  End", qsTr("Go to the start or the latest")],
            ["S", qsTr("Stop it while it works")],
            ["T", qsTr("Write: answer, or tell it something")],
            ["A  D", qsTr("Allow or Deny (Needs your OK)")],
            ["F", qsTr("Bring its terminal forward")],
            ["Esc", qsTr("Back to the board")]
        ] },
        { title: qsTr("Pictures"), keys: [
            ["Click", qsTr("See a picture large")],
            ["←  →", qsTr("Previous or next picture in the chat")],
            ["O", qsTr("Open it in your picture viewer")],
            ["Esc", qsTr("Close the picture")]
        ] },
        { title: qsTr("Writing"), keys: [
            ["Enter", qsTr("Send. While Claude works, it waits in a queue.")],
            ["Shift+Enter", qsTr("New line")],
            ["Shift+Tab", qsTr("Change mode: Auto, Accept edits, Plan")],
            ["↑ / ↓", qsTr("Earlier messages you sent")],
            ["Esc", qsTr("Stop Claude while it works")],
            ["/", qsTr("Commands: /new, /stop, /plan, /model, /effort, /compact, /terminal, /usage, and every skill, matched loosely")],
            ["@", qsTr("Mention a file from the project")],
            ["Ctrl+V", qsTr("Add the picture you copied")],
            ["Ctrl+M", qsTr("Talk instead of typing")],
            ["Ctrl+Enter", qsTr("Commit, in the commit box")]
        ] },
        { title: qsTr("Map"), keys: [
            ["G", qsTr("Big view: the graph fills the window")],
            ["Esc", qsTr("Back from big view, or close the details")],
            [qsTr("Scroll"), qsTr("Zoom in or out where the pointer is")],
            [qsTr("Drag"), qsTr("Move around, or move a dot")],
            [qsTr("Click"), qsTr("Show details for a dot")]
        ] },
        { title: qsTr("Changes"), keys: [
            ["J  K", qsTr("Next or previous line")],
            ["N  P", qsTr("Next or previous part")],
            ["]  [", qsTr("Next or previous file")],
            ["S", qsTr("Stage or unstage the file")],
            ["E", qsTr("Open in editor")],
            ["Home  End", qsTr("First or last line")]
        ] }
    ]

    Flickable {
        id: helpFlick
        anchors.fill: parent
        contentHeight: content.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: Style.CalmScrollBar {}
        Style.WheelArea { flick: helpFlick }

        ColumnLayout {
            id: content
            width: parent.width
            spacing: Style.gap

            Text {
                text: qsTr("Keyboard shortcuts")
                color: Style.text
                font.family: Style.uiFont
                font.pixelSize: Style.title
                font.weight: Font.Medium
                font.letterSpacing: Style.letterSpacing
            }

            Repeater {
                model: help.groups
                delegate: ColumnLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.topMargin: 2
                    spacing: 2
                    Text {
                        text: parent.modelData.title
                        color: Style.dim
                        font.family: Style.uiFont
                        font.pixelSize: Style.small
                        font.weight: Font.Medium
                        font.letterSpacing: Style.letterSpacing
                    }
                    Repeater {
                        model: parent.modelData.keys
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Style.gap
                            Item {
                                Layout.preferredWidth: Style.base * 9
                                Layout.preferredHeight: keyLabel.implicitHeight + 6
                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: keyLabel.implicitWidth + 16
                                    height: keyLabel.implicitHeight + 4
                                    radius: Math.min(4, theme.radius)
                                    color: Style.raised
                                    border.color: Style.hairline
                                    Text {
                                        id: keyLabel
                                        anchors.centerIn: parent
                                        text: modelData[0]
                                        color: Style.text
                                        font.family: Style.codeFont
                                        font.pixelSize: Style.small
                                    }
                                }
                            }
                            BodyText {
                                Layout.fillWidth: true
                                text: modelData[1]
                            }
                        }
                    }
                }
            }
        }
    }
}
