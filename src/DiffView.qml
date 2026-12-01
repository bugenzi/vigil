import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// What changed in one file: removed and added lines with both line numbers.
// Clicking a line opens the editor right there.
Rectangle {
    id: view
    objectName: "diffView"
    color: Style.window

    property var file: null
    // "all" | "staged" | "unstaged"; only offered when the file has both.
    property string mode: "all"
    property var rows: []
    readonly property bool mixed: file !== null && file.staged && file.unstaged
    readonly property bool activeFocusInside: list.activeFocus
    readonly property int removedCount: rows.filter(r => r.kind === "removed").length
    readonly property int addedCount: rows.filter(r => r.kind === "added").length

    signal nextFile()
    signal previousFile()
    signal toggleStage()

    function focusRows() {
        list.forceActiveFocus();
        if (list.currentIndex < 0)
            moveTo(firstLine(0, 1));
    }

    property string loadedKey: ""
    function reload() {
        if (!file) {
            rows = [];
            loadedKey = "";
            return;
        }
        const key = file.absPath + "|" + (mixed ? mode : "all");
        const sameFile = key === loadedKey;
        const y = list.contentY;
        const x = list.contentX;
        const current = list.currentIndex;
        const raw = repo.diff(file.absPath, mixed ? mode : "all");
        // Give each part a label: its function name, or where it starts.
        const out = [];
        for (let i = 0; i < raw.length; ++i) {
            const r = Object.assign({}, raw[i]);
            if (r.kind === "hunk") {
                const next = raw[i + 1];
                const at = next ? (next.newLine > 0 ? next.newLine : next.oldLine) : 0;
                r.label = r.text ? r.text : (at > 0 ? qsTr("From line %1").arg(at) : "");
                r.at = at;
            }
            out.push(r);
        }
        rows = out;
        loadedKey = key;
        if (sameFile) {
            list.contentY = y;
            list.contentX = x;
            list.currentIndex = Math.min(current, rows.length - 1);
        } else {
            list.currentIndex = -1;
            list.contentX = 0;
            list.positionViewAtBeginning();
        }
    }
    onFileChanged: {
        if (!mixed)
            mode = "all";
        reload();
    }
    onModeChanged: reload()

    function lineAt(i) {
        const r = rows[i];
        if (!r)
            return 0;
        return r.newLine > 0 ? r.newLine : (r.oldLine > 0 ? r.oldLine : (r.at || 0));
    }
    function openAt(i) {
        if (file)
            launcher.openInEditor(file.absPath, lineAt(i));
    }
    function moveTo(i) {
        if (i < 0 || i >= rows.length)
            return;
        list.currentIndex = i;
        list.positionViewAtIndex(i, ListView.Contain);
    }
    // The first non-hunk row from `i` going in `step` direction.
    function firstLine(i, step) {
        for (; i >= 0 && i < rows.length; i += step)
            if (rows[i].kind !== "hunk")
                return i;
        return -1;
    }
    function jumpHunk(step) {
        for (let i = list.currentIndex + step; i >= 0 && i < rows.length; i += step) {
            if (rows[i].kind === "hunk") {
                moveTo(i);
                return;
            }
        }
    }

    FontMetrics {
        id: codeMetrics
        font.family: Style.codeFont
        font.pixelSize: Style.code
    }
    readonly property int longest: {
        let n = 0;
        for (const r of rows)
            n = Math.max(n, r.text.length);
        return n;
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0
        visible: view.file !== null

        // ---- File header: one line (a second only for the staged switch).
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: head.implicitHeight + 10
            color: Style.panel

            ColumnLayout {
                id: head
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Style.pad
                anchors.rightMargin: 8
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Style.gap
                    PathCrumbs {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 40
                        path: view.file ? view.file.absPath : ""
                        lastIsFile: true
                        base: repo.root
                        showBase: false
                        maxParts: 3
                        tip: qsTr("Click a folder to open a terminal, or the file to edit it")
                        onSegmentClicked: full => {
                            if (view.file && full === view.file.absPath)
                                launcher.openInEditor(full, 0);
                            else
                                launcher.openTerminal(full);
                        }
                    }
                    // Words and marks, not just colours.
                    Text {
                        text: "−" + view.removedCount + "  +" + view.addedCount
                        color: Style.dim
                        font.family: Style.codeFont
                        font.pixelSize: Style.small
                        HoverHandler { id: countHover }
                        ToolTip.visible: countHover.hovered
                        ToolTip.text: qsTr("Removed %1, added %2 lines").arg(view.removedCount).arg(view.addedCount)
                    }
                    QuietButton {
                        compact: true
                        text: qsTr("Open in editor")
                        onClicked: view.openAt(Math.max(0, list.currentIndex))
                    }
                }

                // Only when the file is partly staged.
                SegmentedSwitch {
                    visible: view.mixed
                    current: view.mode
                    options: [
                        { key: "all", label: qsTr("All") },
                        { key: "staged", label: qsTr("Staged") },
                        { key: "unstaged", label: qsTr("Not staged") }
                    ]
                    onPicked: key => view.mode = key
                }
            }
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: 1
                color: Style.hairline
            }
        }

        // ---- The lines.
        ListView {
            id: list
            objectName: "diffList"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: view.rows
            currentIndex: -1
            activeFocusOnTab: true
            keyNavigationEnabled: false
            highlightMoveDuration: 0
            boundsBehavior: Flickable.StopAtBounds
            flickDeceleration: Style.flickDeceleration
            maximumFlickVelocity: Style.maxFlickVelocity
            // Lines hold no state of their own, so they are safe to reuse.
            reuseItems: true
            bottomMargin: 8
            readonly property bool wrap: Style.settings.wrapDiff
            flickableDirection: wrap ? Flickable.VerticalFlick : Flickable.HorizontalAndVerticalFlick
            contentWidth: wrap ? width : Math.max(width, Math.round(codeMetrics.averageCharacterWidth * (view.longest + 2)) + Style.code * 14)
            ScrollBar.vertical: Style.CalmScrollBar {}
            ScrollBar.horizontal: Style.CalmScrollBar { visible: !list.wrap }

            Style.WheelArea {
                id: wheelArea
                flick: list
            }

            Keys.onPressed: event => {
                const k = event.key;
                if (k === Qt.Key_J || k === Qt.Key_Down) {
                    view.moveTo(Math.min(view.rows.length - 1, list.currentIndex + 1));
                } else if (k === Qt.Key_K || k === Qt.Key_Up) {
                    view.moveTo(Math.max(0, list.currentIndex - 1));
                } else if (k === Qt.Key_N) {
                    view.jumpHunk(1);
                } else if (k === Qt.Key_P) {
                    view.jumpHunk(-1);
                } else if (k === Qt.Key_BracketRight) {
                    view.nextFile();
                } else if (k === Qt.Key_BracketLeft) {
                    view.previousFile();
                } else if (k === Qt.Key_S) {
                    view.toggleStage();
                } else if (k === Qt.Key_E || k === Qt.Key_Return || k === Qt.Key_Enter) {
                    view.openAt(Math.max(0, list.currentIndex));
                } else if (k === Qt.Key_PageDown) {
                    Style.scrollBy(list, wheelArea.glide, list.height * 0.85, true);
                } else if (k === Qt.Key_PageUp) {
                    Style.scrollBy(list, wheelArea.glide, -list.height * 0.85, true);
                } else if (k === Qt.Key_Home) {
                    view.moveTo(view.firstLine(0, 1));
                    list.positionViewAtBeginning();
                } else if (k === Qt.Key_End) {
                    view.moveTo(view.firstLine(view.rows.length - 1, -1));
                    list.positionViewAtEnd();
                } else {
                    return;
                }
                event.accepted = true;
            }

            delegate: Item {
                id: slot
                required property var modelData
                required property int index
                width: Math.max(ListView.view.width, ListView.view.contentWidth)
                height: modelData.kind === "hunk" ? hunk.height : (diffLine.visible ? diffLine.height : note.height)

                // A part of the file: a quiet divider with where it is.
                Rectangle {
                    id: hunk
                    visible: slot.modelData.kind === "hunk"
                    width: parent.width
                    height: visible ? hunkText.implicitHeight + (slot.index === 0 ? 8 : 16) : 0
                    color: "transparent"
                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: hunkText.implicitHeight + 6
                        color: list.currentIndex === slot.index ? Style.tint(theme.accent, 0.18) : Style.hunkBg
                        border.width: list.activeFocus && list.currentIndex === slot.index ? 2 : 0
                        border.color: theme.accent
                        Text {
                            id: hunkText
                            anchors.verticalCenter: parent.verticalCenter
                            x: Style.pad
                            width: list.width - 2 * Style.pad
                            elide: Text.ElideRight
                            text: "⋯  " + (slot.modelData.label || "")
                            color: Style.dim
                            font.family: Style.codeFont
                            font.pixelSize: Style.small
                        }
                    }
                }

                DiffLine {
                    id: diffLine
                    visible: ["context", "added", "removed"].indexOf(slot.modelData.kind) >= 0
                    width: list.wrap ? list.width : parent.width
                    kind: slot.modelData.kind
                    text: slot.modelData.text
                    oldLine: slot.modelData.oldLine
                    newLine: slot.modelData.newLine
                    wrap: list.wrap
                    current: list.currentIndex === slot.index || lineMouse.containsMouse
                    focusRing: list.activeFocus && list.currentIndex === slot.index
                }

                BodyText {
                    id: note
                    visible: !diffLine.visible && !hunk.visible
                    width: list.width
                    padding: Style.pad
                    color: Style.dim
                    text: slot.modelData.kind === "binary" ? qsTr("This is a binary file, so there are no lines to show.") : slot.modelData.text
                }

                MouseArea {
                    id: lineMouse
                    anchors.fill: parent
                    enabled: slot.modelData.kind !== "binary" && slot.modelData.kind !== "note"
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        list.currentIndex = slot.index;
                        list.forceActiveFocus();
                        view.openAt(slot.index);
                    }
                    ToolTip.visible: containsMouse && view.lineAt(slot.index) > 0
                    ToolTip.delay: 900
                    ToolTip.text: qsTr("Open in editor at line %1").arg(view.lineAt(slot.index))
                }
            }
        }
    }

    BodyText {
        anchors.centerIn: parent
        visible: view.file === null
        color: Style.dim
        text: qsTr("Pick a file to see what changed.")
    }
    BodyText {
        anchors.centerIn: parent
        visible: view.file !== null && view.rows.length === 0
        color: Style.dim
        text: qsTr("Nothing to show for this file here.")
    }
}
