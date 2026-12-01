import QtQuick
import QtQuick.Layouts

// The removed and added text of one Edit or Write, as diff lines. Long
// edits fold after `foldAt` lines with a "Show all" button.
ColumnLayout {
    id: mini
    property string oldText: ""
    property string newText: ""
    property int foldAt: 8
    property bool expanded: false

    readonly property var lines: {
        const out = [];
        // A file's final newline is not a line of its own.
        const split = t => t.replace(/\n$/, "").split("\n");
        if (oldText !== "")
            for (const l of split(oldText))
                out.push({ kind: "removed", text: l });
        if (newText !== "")
            for (const l of split(newText))
                out.push({ kind: "added", text: l });
        return out;
    }
    readonly property bool folds: lines.length > foldAt + 2

    spacing: 0

    Repeater {
        model: mini.folds && !mini.expanded ? mini.lines.slice(0, mini.foldAt) : mini.lines
        delegate: DiffLine {
            required property var modelData
            Layout.fillWidth: true
            kind: modelData.kind
            text: modelData.text
            showNumbers: false
            wrap: true
        }
    }

    QuietButton {
        visible: mini.folds
        compact: true
        Layout.topMargin: 4
        text: mini.expanded ? qsTr("Show less") : qsTr("Show all %n lines", "", mini.lines.length)
        onClicked: mini.expanded = !mini.expanded
    }
}
