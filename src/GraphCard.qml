import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Details for the node clicked in the graph. A file: where it is, how often
// Claude read and changed it, and why it last changed. A prompt: what you
// asked, and the files Claude touched for it.
Rectangle {
    id: card
    objectName: "graphCard"
    property var node: null
    property var links: []
    // Bumped by the graph whenever the transcript's data changes.
    property int revision: 0
    property real maxHeight: 400
    // A short sheet along the bottom of the pane: long texts fold sooner.
    property bool compact: false

    signal closeRequested()
    signal nodeRequested(string id)
    signal showChanges(string path)
    signal showInChat(int row)

    readonly property var d: { revision; return node ? node.data : null }
    readonly property bool isFile: d !== null && d.kind === "file"

    // The newest reason Claude gave for changing this file.
    readonly property string why: {
        if (!isFile || d.edits === 0)
            return "";
        const edits = transcript.fileEdits(d.path);
        for (let i = edits.length - 1; i >= 0; --i)
            if (edits[i].reason && edits[i].reason.trim() !== "")
                return edits[i].reason.trim();
        return "";
    }
    // The whole prompt for a turn (the node only keeps its first line).
    readonly property string prompt: {
        if (!d || isFile)
            return "";
        const row = transcript.get(d.row);
        return row && row.text ? row.text : d.label;
    }
    // Files this turn touched, each once, strongest action first.
    readonly property var turnFiles: {
        if (!d || isFile)
            return [];
        const rank = { create: 3, edit: 2, read: 1 };
        const byId = {};
        const out = [];
        for (const l of links) {
            if (l.source.id !== node.id)
                continue;
            const f = byId[l.target.id];
            if (!f) {
                byId[l.target.id] = { id: l.target.id, name: l.target.data.label, action: l.action };
                out.push(byId[l.target.id]);
            } else if (rank[l.action] > rank[f.action]) {
                f.action = l.action;
            }
        }
        out.sort((a, b) => rank[b.action] - rank[a.action]);
        return out;
    }

    function actionWord(a) {
        return a === "create" ? qsTr("created") : a === "edit" ? qsTr("edited") : qsTr("read");
    }

    height: Math.min(maxHeight, content.implicitHeight + 2 * Style.pad)
    radius: Style.radius
    color: Style.panel
    border.color: Style.hairline
    opacity: visible ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 160 } }

    // Clicks inside the card stay in the card.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
    }

    Flickable {
        id: flick
        anchors.fill: parent
        anchors.margins: 1
        contentHeight: content.implicitHeight + 2 * Style.pad - 2
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: Style.CalmScrollBar {}
        Style.WheelArea { flick: flick }

        ColumnLayout {
            id: content
            x: Style.pad - 1
            y: Style.pad - 1
            width: card.width - 2 * Style.pad
            spacing: Style.gap

            RowLayout {
                Layout.fillWidth: true
                spacing: Style.gap
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        Layout.fillWidth: true
                        text: !card.d ? "" : card.isFile ? (card.d.created ? qsTr("New file") : card.d.edits > 0 ? qsTr("Changed file") : qsTr("File Claude read"))
                                                         : qsTr("Turn %1 · your prompt").arg(card.d.turn)
                        color: Style.faint
                        font.family: Style.uiFont
                        font.pixelSize: Style.small
                        font.letterSpacing: Style.letterSpacing
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: card.isFile
                        text: card.isFile ? card.d.label : ""
                        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                        color: Style.text
                        font.family: Style.uiFont
                        font.pixelSize: Style.title
                        font.weight: Font.Medium
                        font.letterSpacing: Style.letterSpacing
                    }
                }
                QuietButton {
                    Layout.alignment: Qt.AlignTop
                    compact: true
                    flat: true
                    text: qsTr("Close")
                    onClicked: card.closeRequested()
                }
            }

            // ---- A file.
            Text {
                Layout.fillWidth: true
                visible: card.isFile
                text: card.isFile ? Style.shortPath(card.d.path) : ""
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                color: Style.faint
                font.family: Style.uiFont
                font.pixelSize: Style.small
                font.letterSpacing: Style.letterSpacing
            }
            Text {
                Layout.fillWidth: true
                visible: card.isFile
                text: card.isFile ? qsTr("Read %1 · Edited %2").arg(card.d.reads).arg(card.d.edits) : ""
                wrapMode: Text.Wrap
                color: Style.dim
                font.family: Style.uiFont
                font.pixelSize: Style.small
                font.letterSpacing: Style.letterSpacing
            }
            Rectangle {
                Layout.fillWidth: true
                visible: card.isFile && card.d.edits > 0
                Layout.preferredHeight: whyCol.implicitHeight + 2 * Style.gap
                radius: Style.radiusSmall
                color: Style.raised
                Rectangle {
                    width: 2
                    height: parent.height - 2 * Style.gap
                    y: Style.gap
                    radius: 1
                    color: Style.tint(theme.accent, 0.8)
                }
                ColumnLayout {
                    id: whyCol
                    x: Style.pad
                    y: Style.gap
                    width: parent.width - Style.pad - Style.gap
                    spacing: 2
                    Text {
                        text: qsTr("Why")
                        color: Style.faint
                        font.family: Style.uiFont
                        font.pixelSize: Style.small
                        font.letterSpacing: Style.letterSpacing
                    }
                    BodyText {
                        Layout.fillWidth: true
                        text: card.why !== "" ? card.why : qsTr("Claude didn't say why.")
                        color: card.why !== "" ? Style.text : Style.dim
                        font.pixelSize: Style.small
                        lineHeight: 1.3
                        maximumLineCount: card.compact ? 4 : 10
                        elide: Text.ElideRight
                    }
                }
            }
            BodyText {
                Layout.fillWidth: true
                visible: card.isFile && card.d.edits === 0
                text: qsTr("Claude only read this file.")
                color: Style.dim
                font.pixelSize: Style.small
            }

            // ---- A prompt.
            BodyText {
                Layout.fillWidth: true
                visible: !card.isFile && card.d !== null
                text: card.prompt
                lineHeight: 1.3
                maximumLineCount: card.compact ? 4 : 12
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                Layout.topMargin: 2
                visible: card.turnFiles.length > 0
                text: qsTr("Files in this turn (%1)").arg(card.turnFiles.length)
                color: Style.faint
                font.family: Style.uiFont
                font.pixelSize: Style.small
                font.letterSpacing: Style.letterSpacing
            }
            Flow {
                Layout.fillWidth: true
                visible: card.turnFiles.length > 0
                spacing: 6
                Repeater {
                    model: card.turnFiles
                    delegate: QuietButton {
                        required property var modelData
                        compact: true
                        text: modelData.name + "  ·  " + card.actionWord(modelData.action)
                        ToolTip.visible: hovered
                        ToolTip.delay: 400
                        ToolTip.text: qsTr("Show %1 in the graph").arg(modelData.name)
                        onClicked: card.nodeRequested(modelData.id)
                    }
                }
            }

            // ---- Actions.
            Flow {
                Layout.fillWidth: true
                Layout.topMargin: 2
                spacing: 6
                QuietButton {
                    compact: true
                    visible: card.isFile
                    text: qsTr("Open in editor")
                    onClicked: launcher.openInEditor(card.d.path, 0)
                }
                QuietButton {
                    compact: true
                    visible: card.d !== null
                    text: qsTr("Show in chat")
                    onClicked: card.showInChat(card.d.row)
                }
                QuietButton {
                    compact: true
                    visible: card.isFile && card.d.edits > 0
                    text: qsTr("Show changes")
                    ToolTip.visible: hovered
                    ToolTip.delay: 400
                    ToolTip.text: qsTr("Each change, with Claude's reason, in the Work log")
                    onClicked: card.showChanges(card.d.path)
                }
            }
        }
    }
}
