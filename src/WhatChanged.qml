import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// "What changed" in one finished turn, from Activity::summarize: a plain
// sentence, then each file with lines added and removed, then the tests
// and whether they passed. A file opens its diff (fileClicked). Marks are
// words and signs (+3 −1, ✓ passed, ✕ failed), never colour alone.
ColumnLayout {
    id: box
    // {files, tests, words} from sessions or transcript.turnChanges.
    property var changes: ({})
    // At most this many files listed; the rest as "and 3 more".
    property int maxFiles: 6
    signal fileClicked(string path)

    readonly property var files: changes && changes.files ? changes.files : []
    readonly property var tests: changes && changes.tests ? changes.tests : []
    readonly property var lastTest: tests.length ? tests[tests.length - 1] : null
    visible: !!(changes && changes.words)
    spacing: 4

    Text {
        Layout.fillWidth: true
        text: qsTr("What changed")
        color: Style.dim
        font.family: Style.uiFont
        font.pixelSize: Style.small
        font.weight: Font.DemiBold
        font.letterSpacing: Style.letterSpacing + 0.4
    }
    BodyText {
        Layout.fillWidth: true
        text: box.changes ? (box.changes.words || "") : ""
        color: Style.text
        font.pixelSize: Style.small
    }

    Repeater {
        model: box.files.slice(0, box.maxFiles)
        delegate: Item {
            id: fileRow
            required property var modelData
            Layout.fillWidth: true
            implicitHeight: fileLine.implicitHeight + 6
            HoverHandler { id: fileHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: box.fileClicked(fileRow.modelData.path) }
            ToolTip.visible: fileHover.hovered
            ToolTip.text: qsTr("Show what changed in %1").arg(Style.shortPath(fileRow.modelData.path))
            RowLayout {
                id: fileLine
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.gap
                Text {
                    Layout.fillWidth: true
                    text: fileRow.modelData.name + (fileRow.modelData.created ? "  " + qsTr("(new)") : "")
                    elide: Text.ElideMiddle
                    color: Style.text
                    font.family: Style.codeFont
                    font.pixelSize: Style.small
                    font.underline: fileHover.hovered
                }
                Text {
                    text: "+" + fileRow.modelData.added
                    color: Style.dim
                    font.family: Style.codeFont
                    font.pixelSize: Style.small
                }
                Text {
                    text: "−" + fileRow.modelData.removed
                    color: Style.dim
                    font.family: Style.codeFont
                    font.pixelSize: Style.small
                }
            }
        }
    }
    Text {
        visible: box.files.length > box.maxFiles
        text: qsTr("and %1 more").arg(box.files.length - box.maxFiles)
        color: Style.dim
        font.family: Style.uiFont
        font.pixelSize: Style.small
    }

    // The last test run: a sign and a word, then the command.
    RowLayout {
        Layout.fillWidth: true
        visible: !!box.lastTest
        spacing: Style.gap
        Text {
            text: !box.lastTest ? "" : !box.lastTest.done ? "…"
                  : box.lastTest.passed ? "✓ " + qsTr("passed") : "✕ " + qsTr("failed")
            color: box.lastTest && box.lastTest.done && !box.lastTest.passed ? theme.attention : Style.text
            font.family: Style.uiFont
            font.pixelSize: Style.small
            font.weight: Font.DemiBold
        }
        Text {
            Layout.fillWidth: true
            text: box.lastTest ? box.lastTest.command : ""
            elide: Text.ElideRight
            color: Style.dim
            font.family: Style.codeFont
            font.pixelSize: Style.small
        }
    }
}
