import QtCore
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// The work log: what Claude is doing and has changed in this chat, straight
// from the chat itself, so it works in any folder, git or not. Claude's plan
// and the file it is editing sit on top, then every file it changed. Picking
// a file tells its story below: each edit, with Claude's reason for it.
Rectangle {
    id: pane
    color: Style.window

    // Asked to show a file in the Git tab.
    signal gitDiffRequested(string path)

    readonly property bool activeFocusInside: fileList.activeFocus || story.activeFocus
    property string selectedPath: ""
    readonly property var selectedInfo: {
        for (const f of transcript.fileSummary)
            if (f.path === selectedPath)
                return f;
        return null;
    }
    readonly property bool inGit: {
        for (const f of repo.files)
            if (f.absPath === selectedPath)
                return true;
        return false;
    }
    readonly property var todos: transcript.todos
    readonly property int todosDone: todos.filter(t => t.status === "completed").length
    readonly property var todoNow: {
        for (const t of todos)
            if (t.status === "in_progress")
                return t;
        return null;
    }

    Settings {
        id: saved
        category: "workLog"
        property bool planOpen: true
        property real listShare: 0.42
    }

    function focusList() { fileList.forceActiveFocus() }

    function selectFile(path) {
        selectedPath = path;
        syncEdits();
        story.positionViewAtBeginning();
        for (let i = 0; i < fileModel.count; ++i) {
            if (fileModel.get(i).path === path) {
                fileList.currentIndex = i;
                Qt.callLater(() => fileList.positionViewAtIndex(i, ListView.Contain));
                return;
            }
        }
        fileList.currentIndex = -1;
    }

    function stepFile(delta) {
        if (fileModel.count === 0)
            return;
        const i = Math.max(0, Math.min(fileModel.count - 1, fileList.currentIndex + delta));
        selectFile(fileModel.get(i).path);
    }

    // Lines in a block of text, the way MiniDiff splits it.
    function lineCount(t) {
        return t === "" ? 0 : t.replace(/\n$/, "").split("\n").length;
    }

    // Both lists are updated in place, so rows that stay keep their state
    // (a "Show all" that was opened) and the scroll position holds.
    function syncModel(model, next, key) {
        let same = next.length >= model.count;
        for (let i = 0; same && i < model.count; ++i)
            same = model.get(i)[key] === next[i][key];
        if (!same)
            model.clear();
        for (let i = 0; i < next.length; ++i) {
            if (i < model.count)
                model.set(i, next[i]);
            else
                model.append(next[i]);
        }
    }

    function syncFiles() {
        const y = fileList.contentY;
        const next = transcript.fileSummary;
        let same = next.length === fileModel.count;
        for (let i = 0; same && i < next.length; ++i)
            same = fileModel.get(i).path === next[i].path;
        if (same) {
            for (let i = 0; i < next.length; ++i)
                fileModel.set(i, next[i]);
        } else {
            fileModel.clear();
            for (const f of next)
                fileModel.append(f);
            fileList.contentY = y;
        }
        let idx = -1;
        for (let i = 0; i < fileModel.count; ++i)
            if (fileModel.get(i).path === selectedPath)
                idx = i;
        if (idx < 0 && selectedPath !== "")
            selectedPath = "";
        fileList.currentIndex = idx;
    }

    function syncEdits() {
        const next = selectedPath ? transcript.fileEdits(selectedPath) : [];
        syncModel(editModel, next, "row");
    }

    ListModel { id: fileModel }
    ListModel { id: editModel }

    Connections {
        target: transcript
        function onWorkChanged() {
            pane.syncFiles();
            pane.syncEdits();
        }
        function onLoaded() {
            pane.selectedPath = "";
            pane.syncFiles();
            pane.syncEdits();
        }
    }
    Component.onCompleted: syncFiles()

    FontMetrics {
        id: smallMetrics
        font.family: Style.uiFont
        font.pixelSize: Style.small
        font.weight: Font.Medium
    }

    // Nothing to show yet.
    BodyText {
        anchors.centerIn: parent
        width: Math.min(parent.width - 2 * Style.pad, 440)
        horizontalAlignment: Text.AlignHCenter
        color: Style.dim
        visible: fileModel.count === 0 && pane.todos.length === 0 && !nowLine.shown
        text: transcript.file === "" ? qsTr("Pick a chat to see what Claude changed in it.")
                                     : qsTr("Claude hasn't changed any files in this chat yet.")
    }

    SplitView {
        id: split
        anchors.fill: parent
        orientation: Qt.Vertical
        visible: fileModel.count > 0 || pane.todos.length > 0 || nowLine.shown

        handle: Rectangle {
            implicitHeight: 7
            color: SplitHandle.pressed || SplitHandle.hovered ? Style.tint(theme.accent, 0.4) : Style.window
            Rectangle {
                anchors.centerIn: parent
                height: 1
                width: parent.width
                color: Style.hairline
            }
        }

        // ---- Plan, now, and the files.
        ListView {
            id: fileList
            SplitView.fillHeight: pane.selectedPath === ""
            SplitView.preferredHeight: Math.round(split.height * saved.listShare)
            SplitView.minimumHeight: Style.rowHeight * 2
            onHeightChanged: {
                if (pane.selectedPath !== "" && split.height > 0 && split.resizing)
                    saved.listShare = Math.max(0.15, Math.min(0.85, height / split.height));
                else if (currentIndex >= 0)
                    positionViewAtIndex(currentIndex, ListView.Contain);
            }
            clip: true
            model: fileModel
            currentIndex: -1
            activeFocusOnTab: true
            keyNavigationEnabled: false
            boundsBehavior: Flickable.StopAtBounds
            highlightMoveDuration: 0
            bottomMargin: Style.gap
            ScrollBar.vertical: ScrollBar {}

            Keys.onPressed: event => {
                if (event.key === Qt.Key_J || event.key === Qt.Key_Down) {
                    pane.stepFile(1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_K || event.key === Qt.Key_Up) {
                    pane.stepFile(-1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_E) {
                    if (pane.selectedPath)
                        launcher.openInEditor(pane.selectedPath, 0);
                    event.accepted = true;
                }
            }

            header: Column {
                width: fileList.width
                topPadding: Style.gap
                bottomPadding: 4
                spacing: Style.gap

                // ---- Plan: Claude's to-do list.
                Rectangle {
                    id: planCard
                    x: Style.pad
                    width: parent.width - 2 * Style.pad
                    visible: pane.todos.length > 0
                    height: planCol.implicitHeight + 2 * Style.gap
                    radius: Math.min(8, theme.radius)
                    color: Style.panel
                    border.color: Style.hairline

                    ColumnLayout {
                        id: planCol
                        x: Style.gap
                        y: Style.gap
                        width: parent.width - 2 * Style.gap
                        spacing: 4

                        // The header folds the plan away and back.
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.max(Style.rowHeight - 6, planHead.implicitHeight + 8)
                            radius: Math.min(6, theme.radius)
                            color: planMouse.containsMouse ? Style.hover : "transparent"
                            activeFocusOnTab: true
                            Keys.onSpacePressed: saved.planOpen = !saved.planOpen
                            Keys.onReturnPressed: saved.planOpen = !saved.planOpen
                            border.width: activeFocus ? 2 : 0
                            border.color: theme.accent

                            RowLayout {
                                id: planHead
                                anchors.fill: parent
                                anchors.leftMargin: 6
                                anchors.rightMargin: 6
                                spacing: 8
                                Text {
                                    Layout.fillWidth: true
                                    text: qsTr("Plan · %1 of %2 done").arg(pane.todosDone).arg(pane.todos.length)
                                    wrapMode: Text.Wrap
                                    color: Style.text
                                    font.family: Style.uiFont
                                    font.pixelSize: Style.base
                                    font.weight: Font.Medium
                                    font.letterSpacing: Style.letterSpacing
                                }
                                Text {
                                    text: saved.planOpen ? qsTr("Hide") : qsTr("Show")
                                    color: Style.dim
                                    font.family: Style.uiFont
                                    font.pixelSize: Style.small
                                    font.letterSpacing: Style.letterSpacing
                                }
                            }
                            MouseArea {
                                id: planMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: saved.planOpen = !saved.planOpen
                            }
                        }

                        Repeater {
                            // Folded, the plan still shows the step Claude is on.
                            model: saved.planOpen ? pane.todos : (pane.todoNow ? [pane.todoNow] : [])
                            delegate: Rectangle {
                                id: todoRow
                                required property var modelData
                                readonly property string status: modelData.status || "pending"
                                readonly property bool now: status === "in_progress"
                                readonly property bool done: status === "completed"
                                Layout.fillWidth: true
                                Layout.preferredHeight: todoLine.implicitHeight + 8
                                radius: Math.min(4, theme.radius)
                                color: now ? Style.tint(theme.accent, 0.14) : "transparent"

                                Rectangle {
                                    visible: todoRow.now
                                    width: 4
                                    height: parent.height
                                    radius: 2
                                    color: theme.accent
                                }

                                RowLayout {
                                    id: todoLine
                                    x: 12
                                    y: 4
                                    width: parent.width - 18
                                    spacing: 8
                                    Text {
                                        Layout.alignment: Qt.AlignTop
                                        Layout.preferredWidth: Math.round(Style.base * 1.2)
                                        text: todoRow.done ? "✓" : todoRow.now ? "▶" : "○"
                                        color: todoRow.done ? Style.addedBar : todoRow.now ? theme.accent : Style.faint
                                        font.pixelSize: Style.base
                                        font.weight: Font.Bold
                                        horizontalAlignment: Text.AlignHCenter
                                    }
                                    Text {
                                        Layout.alignment: Qt.AlignTop
                                        Layout.topMargin: Math.round((Style.base - Style.small) / 2)
                                        Layout.preferredWidth: Math.ceil(Math.max(smallMetrics.advanceWidth(qsTr("Done")),
                                                                                  smallMetrics.advanceWidth(qsTr("Now")),
                                                                                  smallMetrics.advanceWidth(qsTr("Next")))) + 4
                                        text: todoRow.done ? qsTr("Done") : todoRow.now ? qsTr("Now") : qsTr("Next")
                                        color: todoRow.now ? Style.text : Style.dim
                                        font.family: Style.uiFont
                                        font.pixelSize: Style.small
                                        font.weight: Font.Medium
                                        font.letterSpacing: Style.letterSpacing
                                    }
                                    BodyText {
                                        Layout.fillWidth: true
                                        text: todoRow.now && todoRow.modelData.activeForm ? todoRow.modelData.activeForm
                                                                                         : todoRow.modelData.content
                                        color: todoRow.done ? Style.dim : Style.text
                                        font.weight: todoRow.now ? Font.DemiBold : Font.Normal
                                        lineHeight: 1.25
                                    }
                                }
                            }
                        }
                    }
                }

                // ---- Now: the file being edited this moment.
                Rectangle {
                    id: nowLineBox
                    x: Style.pad
                    width: parent.width - 2 * Style.pad
                    visible: nowLine.shown
                    height: Math.max(Style.rowHeight, nowRow.implicitHeight + 10)
                    radius: Math.min(8, theme.radius)
                    color: nowMouse.containsMouse && transcript.activeFile ? Style.hover : Style.raised
                    border.color: Style.tint(theme.accent, 0.5)

                    RowLayout {
                        id: nowRow
                        anchors.fill: parent
                        anchors.leftMargin: Style.gap
                        anchors.rightMargin: Style.gap
                        spacing: Style.gap
                        InkSpinner {
                            Layout.preferredWidth: Math.round(Style.base * 1.6)
                            running: nowLine.shown
                        }
                        Text {
                            Layout.fillWidth: true
                            text: transcript.activeFile
                                  ? qsTr("Editing %1").arg(Style.fileName(transcript.activeFile))
                                  : qsTr("Claude is working…")
                            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                            color: Style.text
                            font.family: Style.uiFont
                            font.pixelSize: Style.base
                            font.weight: Font.Medium
                            font.letterSpacing: Style.letterSpacing
                        }
                        Text {
                            visible: transcript.activeFile !== ""
                            text: qsTr("Show")
                            color: Style.dim
                            font.family: Style.uiFont
                            font.pixelSize: Style.small
                            font.letterSpacing: Style.letterSpacing
                        }
                    }
                    MouseArea {
                        id: nowMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: transcript.activeFile !== ""
                        cursorShape: Qt.PointingHandCursor
                        onClicked: pane.selectFile(transcript.activeFile)
                    }
                }

                // ---- Files heading.
                SectionLabel {
                    x: Style.pad
                    width: parent.width - 2 * Style.pad
                    text: fileModel.count > 0 ? qsTr("Files Claude changed (%1)").arg(fileModel.count)
                                              : qsTr("Files Claude changed")
                }
                BodyText {
                    x: Style.pad
                    width: parent.width - 2 * Style.pad
                    visible: fileModel.count === 0
                    color: Style.dim
                    text: qsTr("Claude hasn't changed any files in this chat yet.")
                }
            }

            delegate: Rectangle {
                id: fileRow
                required property int index
                required property string path
                required property string name
                required property string dir
                required property int edits
                required property bool created
                required property int failed
                required property double lastMs
                required property bool active
                readonly property bool selected: path === pane.selectedPath

                objectName: "workFile:" + name
                width: ListView.view.width
                height: Math.max(Style.rowHeight + 8, rowLine.implicitHeight + 18)
                color: selected ? Style.selected : fileMouse.containsMouse ? Style.hover : "transparent"
                Behavior on color { ColorAnimation { duration: 120 } }

                Rectangle {
                    width: 2
                    height: parent.height
                    color: theme.accent
                    visible: fileRow.selected
                }
                Rectangle {
                    x: Style.pad
                    anchors.bottom: parent.bottom
                    width: parent.width - 2 * Style.pad
                    height: 1
                    color: Style.hairline
                }
                Rectangle {
                    anchors.fill: parent
                    color: "transparent"
                    // Keyboard focus: a hairline, enough to find your place without
                    // boxing the row in.
                    border.width: 1
                    border.color: Style.tint(theme.accent, 0.55)
                    radius: Style.radiusSmall
                    visible: fileList.activeFocus && fileList.currentIndex === fileRow.index
                }

                MouseArea {
                    id: fileMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        pane.selectFile(fileRow.path);
                        fileList.forceActiveFocus();
                    }
                    onDoubleClicked: launcher.openInEditor(fileRow.path, 0)
                }

                RowLayout {
                    id: rowLine
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: Style.pad
                    anchors.rightMargin: Style.pad
                    spacing: 10

                    // Inked in for a file Claude made, open for one it changed;
                    // the words on the right say which.
                    InkMark {
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: Math.round(Style.base * 0.35)
                        filled: fileRow.created
                        tone: Style.statusColor(fileRow.created ? "added" : "modified")
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Text {
                            Layout.fillWidth: true
                            text: fileRow.name
                            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                            color: Style.text
                            font.family: Style.uiFont
                            font.pixelSize: Style.base
                            font.weight: Font.Medium
                            font.letterSpacing: Style.letterSpacing
                        }
                        Text {
                            Layout.fillWidth: true
                            visible: fileRow.dir !== ""
                            text: fileRow.dir
                            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                            maximumLineCount: 2
                            elide: Text.ElideLeft
                            color: Style.faint
                            font.family: Style.uiFont
                            font.pixelSize: Style.small
                            font.letterSpacing: Style.letterSpacing
                        }
                    }

                    ColumnLayout {
                        Layout.alignment: Qt.AlignTop
                        spacing: 0
                        Text {
                            Layout.alignment: Qt.AlignRight
                            text: (fileRow.created ? qsTr("new") : qsTr("edited")) + " · "
                                  + qsTr("%n edits", "", fileRow.edits) + " · " + Style.timeAgo(fileRow.lastMs)
                            color: Style.dim
                            font.family: Style.uiFont
                            font.pixelSize: Style.small
                            font.letterSpacing: Style.letterSpacing
                        }
                        Text {
                            Layout.alignment: Qt.AlignRight
                            visible: fileRow.active
                            text: qsTr("Editing…")
                            color: theme.accent
                            font.family: Style.uiFont
                            font.pixelSize: Style.small
                            font.weight: Font.Medium
                            font.letterSpacing: Style.letterSpacing
                        }
                        Text {
                            Layout.alignment: Qt.AlignRight
                            visible: fileRow.failed > 0
                            text: qsTr("%n failed", "", fileRow.failed)
                            color: Style.removedBar
                            font.family: Style.uiFont
                            font.pixelSize: Style.small
                            font.weight: Font.Medium
                            font.letterSpacing: Style.letterSpacing
                        }
                    }
                }
            }
        }

        // ---- The selected file's story.
        Rectangle {
            id: storyBox
            visible: pane.selectedPath !== ""
            SplitView.minimumHeight: Style.rowHeight * 4
            SplitView.fillHeight: true
            color: Style.window

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: storyHead.implicitHeight + 2 * Style.gap
                    color: Style.panel

                    ColumnLayout {
                        id: storyHead
                        x: Style.pad
                        y: Style.gap
                        width: parent.width - Style.pad - 10
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Style.gap
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                Text {
                                    Layout.fillWidth: true
                                    text: Style.fileName(pane.selectedPath)
                                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                    color: Style.text
                                    font.family: Style.uiFont
                                    font.pixelSize: Style.title
                                    font.weight: Font.Medium
                                    font.letterSpacing: Style.letterSpacing
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: Style.shortPath(Style.dirName(pane.selectedPath))
                                    elide: Text.ElideLeft
                                    color: Style.faint
                                    font.family: Style.uiFont
                                    font.pixelSize: Style.small
                                    font.letterSpacing: Style.letterSpacing
                                    ToolTip.visible: dirHover.hovered && truncated
                                    ToolTip.text: text
                                    HoverHandler { id: dirHover }
                                }
                            }
                            QuietButton {
                                Layout.alignment: Qt.AlignTop
                                compact: true
                                text: qsTr("Close")
                                onClicked: {
                                    pane.selectedPath = "";
                                    fileList.currentIndex = -1;
                                    pane.syncEdits();
                                }
                            }
                        }

                        Flow {
                            Layout.fillWidth: true
                            spacing: 8
                            QuietButton {
                                compact: true
                                text: qsTr("Open in editor")
                                onClicked: launcher.openInEditor(pane.selectedPath, 0)
                            }
                            QuietButton {
                                compact: true
                                visible: pane.inGit
                                text: qsTr("Git diff")
                                ToolTip.visible: hovered
                                ToolTip.delay: 500
                                ToolTip.text: qsTr("Everything that changed in this file since the last commit")
                                onClicked: pane.gitDiffRequested(pane.selectedPath)
                            }
                        }
                    }
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: 1
                        color: Style.hairline
                    }
                }

                ListView {
                    id: story
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    model: editModel
                    spacing: Style.gap
                    topMargin: Style.gap
                    bottomMargin: Style.gap
                    activeFocusOnTab: true
                    boundsBehavior: Flickable.StopAtBounds
                    reuseItems: false
                    ScrollBar.vertical: ScrollBar {}

                    Keys.onPressed: event => {
                        const step = Style.base * 3;
                        if (event.key === Qt.Key_J || event.key === Qt.Key_Down) {
                            story.flick(0, -step * 20);
                            event.accepted = true;
                        } else if (event.key === Qt.Key_K || event.key === Qt.Key_Up) {
                            story.flick(0, step * 20);
                            event.accepted = true;
                        }
                    }

                    // ListView pins delegates to x: 0, so the card sits inside
                    // a full-width item.
                    delegate: Item {
                        id: editCard
                        required property int index
                        required property int row
                        required property double timeMs
                        required property string tool
                        required property string reason
                        required property string oldText
                        required property string newText
                        required property bool done
                        required property bool isError
                        required property string result
                        readonly property int removedCount: pane.lineCount(oldText)
                        readonly property int addedCount: pane.lineCount(newText)

                        width: ListView.view.width
                        height: cardCol.implicitHeight + 2 * Style.gap

                        Rectangle {
                            x: Style.pad
                            width: parent.width - 2 * Style.pad
                            height: parent.height
                            radius: Math.min(8, theme.radius)
                            color: Style.panel
                            border.color: editCard.isError ? Style.tint(Style.removedBar, 0.6) : Style.line
                        }

                        ColumnLayout {
                            id: cardCol
                            x: Style.pad + Style.gap
                            y: Style.gap
                            width: parent.width - 2 * (Style.pad + Style.gap)
                            spacing: Style.gap

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                Text {
                                    Layout.fillWidth: true
                                    text: qsTr("Edit %1 of %2").arg(editCard.index + 1).arg(editModel.count)
                                          + (editCard.timeMs ? " · " + Style.timeAgo(editCard.timeMs) : "")
                                    wrapMode: Text.Wrap
                                    color: Style.text
                                    font.family: Style.uiFont
                                    font.pixelSize: Style.base
                                    font.weight: Font.Medium
                                    font.letterSpacing: Style.letterSpacing
                                }
                                Text {
                                    visible: !editCard.done
                                    text: qsTr("Running…")
                                    color: Style.dim
                                    font.family: Style.uiFont
                                    font.pixelSize: Style.small
                                    font.letterSpacing: Style.letterSpacing
                                }
                                QuietButton {
                                    compact: true
                                    text: qsTr("Show in chat")
                                    onClicked: win.showChatRow(editCard.row)
                                }
                            }

                            // Why: what Claude said just before this edit.
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: whyCol.implicitHeight + 16
                                radius: Math.min(6, theme.radius)
                                color: Style.raised
                                Rectangle {
                                    width: 4
                                    height: parent.height
                                    radius: 2
                                    color: Style.tint(theme.accent, 0.7)
                                }
                                ColumnLayout {
                                    id: whyCol
                                    x: 14
                                    y: 8
                                    width: parent.width - 24
                                    spacing: 2
                                    Text {
                                        text: qsTr("Why")
                                        color: Style.dim
                                        font.family: Style.uiFont
                                        font.pixelSize: Style.small
                                        font.weight: Font.Medium
                                        font.letterSpacing: Style.letterSpacing
                                    }
                                    BodyText {
                                        Layout.fillWidth: true
                                        text: editCard.reason.trim() !== "" ? editCard.reason.trim()
                                                                             : qsTr("Claude didn't say why for this one.")
                                        color: editCard.reason.trim() !== "" ? Style.text : Style.dim
                                        font.italic: editCard.reason.trim() === ""
                                    }
                                }
                            }

                            // Failed: the edit did not happen.
                            Rectangle {
                                visible: editCard.isError
                                Layout.fillWidth: true
                                Layout.preferredHeight: failCol.implicitHeight + 16
                                radius: Math.min(6, theme.radius)
                                color: Style.errorBg
                                Rectangle {
                                    width: 4
                                    height: parent.height
                                    radius: 2
                                    color: Style.removedBar
                                }
                                ColumnLayout {
                                    id: failCol
                                    x: 14
                                    y: 8
                                    width: parent.width - 24
                                    spacing: 2
                                    Text {
                                        text: qsTr("Failed — this change was not made")
                                        wrapMode: Text.Wrap
                                        Layout.fillWidth: true
                                        color: Style.removedBar
                                        font.family: Style.uiFont
                                        font.pixelSize: Style.base
                                        font.weight: Font.Medium
                                        font.letterSpacing: Style.letterSpacing
                                    }
                                    BodyText {
                                        Layout.fillWidth: true
                                        visible: editCard.result !== ""
                                        code: true
                                        text: editCard.result
                                        maximumLineCount: 8
                                        elide: Text.ElideRight
                                        lineHeight: 1.3
                                    }
                                }
                            }

                            Text {
                                visible: editCard.removedCount + editCard.addedCount > 0
                                text: [editCard.removedCount > 0 ? "<font color='%1'>−</font> %2".arg(Style.removedBar).arg(qsTr("Removed %1").arg(editCard.removedCount)) : "",
                                       editCard.addedCount > 0 ? "<font color='%1'>+</font> %2".arg(Style.addedBar).arg(qsTr("Added %1").arg(editCard.addedCount)) : ""]
                                      .filter(x => x).join(" · ")
                                      .replace(/^/, editCard.isError ? qsTr("Not made:") + " " : "")
                                textFormat: Text.StyledText
                                color: Style.dim
                                font.family: Style.uiFont
                                font.pixelSize: Style.small
                                font.letterSpacing: Style.letterSpacing
                            }

                            MiniDiff {
                                visible: editCard.removedCount + editCard.addedCount > 0
                                Layout.fillWidth: true
                                foldAt: 20
                                oldText: editCard.oldText
                                newText: editCard.newText
                            }
                        }
                    }
                }
            }
        }
    }

    // The "Now" line shows while Claude works or a file edit is in flight.
    QtObject {
        id: nowLine
        readonly property bool shown: chat.running || transcript.activeFile !== ""
    }
}
