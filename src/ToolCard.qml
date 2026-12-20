import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// One tool call: what Claude did, in one line, with the file it touched as a
// chip that shows the file's changes. Edits show their removed and added
// lines; the output stays folded until asked for.
//
// Its kind (run, edit, read, agent, web, skill) shows as a thin bar and a
// tag in the kind's colour, with a shape and a word, never colour alone.
// Commands are coloured lightly; ids are short chips.
Rectangle {
    id: card
    property string tool: ""
    property string summary: ""
    property string filePath: ""
    property string oldText: ""
    property string newText: ""
    property string result: ""
    property bool isError: false
    property bool done: false
    property bool showOutput: isError

    readonly property bool editsFile: tool === "Edit" || tool === "MultiEdit" || tool === "Write" || tool === "NotebookEdit"
    // A skill Claude picked up: its name, and whether you or this project
    // wrote it (tinted more) or it came with Claude or a plugin.
    readonly property bool isSkill: tool === "Skill"
    readonly property string skillName: isSkill ? summary.split(" ")[0] : ""
    readonly property var skill: isSkill ? win.skillInfo(skillName) : null
    readonly property bool customSkill: !!skill && skill.custom
    readonly property bool hasDiff: editsFile && (oldText !== "" || newText !== "")
    // For file tools the chip says it all; other tools show their summary.
    readonly property string line: filePath !== "" ? "" : summary
    readonly property string kind: ink.kindOf(tool)
    readonly property color tone: Style.kindTone(kind)
    readonly property bool isCommand: kind === "run" && line !== ""
    // The line cut into words and ids, when it holds any ids.
    readonly property var parts: isCommand || line === "" ? [] : ink.splitIds(line)
    readonly property bool hasIds: parts.some(p => p.id)

    implicitHeight: col.implicitHeight + 16
    radius: Math.min(8, Math.max(4, theme.radius))
    color: isError ? Style.errorBg : customSkill ? Style.skillBg : isSkill ? Style.skillBgSoft : "transparent"
    border.color: isError ? Style.tint(Style.removedBar, 0.6)
                : isSkill ? Style.tint(Style.skillTone, customSkill ? 0.45 : 0.25) : Style.hairline

    Rectangle {
        visible: card.isError
        width: 4
        height: parent.height
        radius: 2
        color: Style.removedBar
    }
    // The kind's colour, as a thin bar down the left edge.
    Rectangle {
        visible: !card.isError
        x: 1
        y: 6
        width: 3
        height: parent.height - 12
        radius: 1.5
        color: card.kind === "read" || card.kind === "other" ? Style.tint(card.tone, 0.55) : card.tone
    }

    ColumnLayout {
        id: col
        x: 12
        y: 8
        width: parent.width - 24
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            TagLabel {
                text: ink.glyphFor(card.kind) + "  " + ink.wordFor(card.tool)
                tone: card.tone
                ToolTip.visible: tagHover.hovered && ink.wordFor(card.tool) !== card.tool
                ToolTip.delay: 600
                ToolTip.text: card.tool
                HoverHandler { id: tagHover }
            }
            TagLabel {
                visible: card.customSkill
                text: card.skill && card.skill.source === "project" ? qsTr("this project's") : qsTr("yours")
                tone: Style.skillTone
                filled: true
            }

            // The file as a chip: click to see its changes.
            Rectangle {
                visible: card.filePath !== ""
                Layout.preferredWidth: chipText.implicitWidth + 20
                Layout.maximumWidth: col.width * 0.5
                Layout.preferredHeight: Math.max(30, chipText.implicitHeight + 8)
                radius: Math.min(6, theme.radius)
                // The file name alone, outlined only under the pointer.
                color: "transparent"
                border.width: chipMouse.containsMouse ? 1 : 0
                border.color: theme.accent
                Text {
                    id: chipText
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    verticalAlignment: Text.AlignVCenter
                    text: Style.fileName(card.filePath)
                    elide: Text.ElideMiddle
                    color: Style.text
                    font.family: Style.uiFont
                    font.pixelSize: Style.small
                    font.weight: Font.Medium
                    font.letterSpacing: Style.letterSpacing
                }
                MouseArea {
                    id: chipMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: win.showFile(card.filePath)
                    ToolTip.visible: containsMouse
                    ToolTip.delay: 500
                    ToolTip.text: qsTr("Show what Claude changed in %1, and why").arg(Style.shortPath(card.filePath))
                }
            }

            // A command: the program in the run colour, flags dimmer,
            // strings and paths softly tinted.
            Text {
                visible: card.isCommand
                Layout.fillWidth: true
                text: card.isCommand ? ink.command(card.line, Style.commandColors) : ""
                textFormat: Text.StyledText
                elide: Text.ElideRight
                maximumLineCount: 1
                color: Style.dim
                font.family: Style.codeFont
                font.pixelSize: Style.small
            }
            // Words with ids in them: each id a short chip.
            Row {
                id: idRow
                visible: card.hasIds
                Layout.fillWidth: true
                clip: true
                spacing: 4
                Repeater {
                    model: card.hasIds ? card.parts : []
                    delegate: Loader {
                        required property var modelData
                        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                        sourceComponent: modelData.id ? idPart : wordPart
                        Component {
                            id: idPart
                            IdChip { value: modelData.text }
                        }
                        Component {
                            id: wordPart
                            // The last words end in "…" when the line is long.
                            Text {
                                text: modelData.text.trim()
                                width: Math.min(implicitWidth, Math.max(0, idRow.width - (parent ? parent.x : 0)))
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                color: Style.dim
                                font.family: Style.uiFont
                                font.pixelSize: Style.small
                            }
                        }
                    }
                }
            }
            Text {
                visible: card.line !== "" && !card.isCommand && !card.hasIds
                Layout.fillWidth: true
                text: card.line
                elide: Text.ElideRight
                maximumLineCount: 1
                color: card.isSkill ? Style.text : Style.dim
                font.weight: card.isSkill ? Font.Medium : Font.Normal
                font.family: Style.uiFont
                font.pixelSize: Style.small
            }
            Item {
                visible: card.line === ""
                Layout.fillWidth: true
            }

            Text {
                visible: card.isError
                text: qsTr("Failed")
                color: Style.removedBar
                font.family: Style.uiFont
                font.pixelSize: Style.small
                font.weight: Font.Medium
            }
            Text {
                visible: !card.done
                text: qsTr("Running…")
                color: Style.dim
                font.family: Style.uiFont
                font.pixelSize: Style.small
                font.letterSpacing: Style.letterSpacing
            }
            QuietButton {
                visible: card.skill !== null && card.skill.file !== ""
                compact: true
                text: qsTr("Open skill")
                onClicked: launcher.openInEditor(card.skill.file, 0)
            }
            QuietButton {
                visible: card.filePath !== ""
                compact: true
                text: qsTr("Open in editor")
                onClicked: launcher.openInEditor(card.filePath, 0)
            }
            QuietButton {
                visible: card.result !== "" && !card.hasDiff || card.isError
                compact: true
                text: card.showOutput ? qsTr("Hide output") : qsTr("Show output")
                onClicked: card.showOutput = !card.showOutput
            }
        }

        MiniDiff {
            visible: card.hasDiff
            Layout.fillWidth: true
            oldText: card.oldText
            newText: card.newText
        }

        Rectangle {
            visible: card.showOutput && card.result !== ""
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(outputText.implicitHeight + 16, Style.base * 22)
            color: Style.window
            radius: Math.min(4, theme.radius)
            clip: true
            Flickable {
                anchors.fill: parent
                anchors.margins: 8
                contentHeight: outputText.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height
                ScrollBar.vertical: ScrollBar {}
                Text {
                    id: outputText
                    width: parent.width
                    text: card.result
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: card.isError ? Style.text : Style.dim
                    font.family: Style.codeFont
                    font.pixelSize: Style.code
                    lineHeight: 1.3
                }
            }
        }
    }
}
