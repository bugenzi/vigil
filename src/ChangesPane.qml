import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// The git changes in the chat's folder: which files changed, what changed
// in the selected one, and a box to commit what is staged.
Rectangle {
    id: pane
    color: Style.window

    readonly property bool activeFocusInside: fileList.activeFocus || diff.activeFocusInside || message.activeFocus
    property string selectedAbs: ""
    readonly property var selectedFile: {
        for (const f of repo.files)
            if (f.absPath === selectedAbs)
                return f;
        return null;
    }
    readonly property int unstagedCount: repo.files.filter(f => f.unstaged).length

    function focusList() {
        if (fileModel.count > 0)
            fileList.forceActiveFocus();
        else
            message.forceActiveFocus();
    }

    function selectFile(absPath) {
        selectedAbs = absPath;
        for (let i = 0; i < fileModel.count; ++i) {
            if (fileModel.get(i).absPath === absPath) {
                fileList.currentIndex = i;
                Qt.callLater(() => pane.revealFile(i));
                return;
            }
        }
        if (absPath && !selectedFile)
            win.toast(qsTr("%1 has no changes right now").arg(Style.fileName(absPath)));
    }

    // Moves to the next (+1) or previous (−1) file in the list.
    function stepFile(delta) {
        if (fileModel.count === 0)
            return;
        const i = Math.max(0, Math.min(fileModel.count - 1, fileList.currentIndex + delta));
        fileList.currentIndex = i;
        selectedAbs = fileModel.get(i).absPath;
        revealFile(i);
    }

    // Scrolls file `i` into view. The first file of a group also brings its
    // heading ("Not staged yet", "Ready to commit"), which positionViewAtIndex
    // alone would leave just above the top edge.
    function revealFile(i) {
        fileList.positionViewAtIndex(i, ListView.Contain);
        const row = fileList.itemAtIndex(i);
        const first = i === 0 || fileModel.get(i - 1).group !== fileModel.get(i).group;
        if (!row || !first)
            return;
        const top = row.y - fileList.sectionHeight;
        if (top < fileList.contentY)
            fileList.contentY = Math.max(fileList.originY, top);
    }

    // Stage when it has unstaged work, otherwise unstage: one key, and the
    // same key undoes it.
    function toggleStage(file) {
        if (!file)
            return;
        // `file` may be a row of fileModel, which staging rebuilds; read
        // what we need before it goes.
        const path = file.path, name = file.name, unstaged = file.unstaged;
        if (unstaged) {
            if (repo.stage(path))
                win.toast(qsTr("Staged %1").arg(name));
        } else if (repo.unstage(path)) {
            win.toast(qsTr("Unstaged %1").arg(name));
        }
    }

    // Files waiting to be staged come first, then the ones ready to commit.
    // A file with both kinds of change shows in both groups.
    function rows() {
        const out = [];
        for (const f of repo.files)
            if (f.unstaged)
                out.push(Object.assign({ group: qsTr("Not staged yet"), inStaged: false }, f));
        for (const f of repo.files)
            if (f.staged)
                out.push(Object.assign({ group: qsTr("Ready to commit"), inStaged: true }, f));
        return out;
    }

    function sync() {
        const next = rows();
        let same = next.length === fileModel.count;
        for (let i = 0; same && i < next.length; ++i)
            same = fileModel.get(i).absPath === next[i].absPath && fileModel.get(i).inStaged === next[i].inStaged;
        if (same) {
            for (let i = 0; i < next.length; ++i)
                fileModel.set(i, next[i]);
        } else {
            const y = fileList.contentY;
            fileModel.clear();
            for (const r of next)
                fileModel.append(r);
            fileList.contentY = y;
        }
        // Keep the selection on the same file; pick the first one if it went.
        if (!selectedFile && fileModel.count > 0)
            selectedAbs = fileModel.get(0).absPath;
        let idx = -1;
        for (let i = 0; i < fileModel.count; ++i)
            if (fileModel.get(i).absPath === selectedAbs) {
                idx = i;
                break;
            }
        fileList.currentIndex = idx;
    }

    ListModel { id: fileModel }

    Connections {
        target: repo
        function onChanged() { pane.sync() }
        function onPathChanged() { pane.selectedAbs = "" }
    }
    Component.onCompleted: sync()

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // ---- Header.
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: header.implicitHeight + 20
            color: Style.panel

            RowLayout {
                id: header
                anchors.fill: parent
                anchors.leftMargin: Style.pad
                anchors.rightMargin: 10
                spacing: Style.gap

                // Which repository this is, as one line; a long path loses
                // its start, never its project name.
                Text {
                    Layout.fillWidth: true
                    text: repo.root !== "" ? qsTr("Repo: %1").arg(Style.shortPath(repo.root)) : qsTr("No git repository")
                    elide: Text.ElideLeft
                    maximumLineCount: 1
                    color: Style.text
                    font.family: Style.uiFont
                    font.pixelSize: Style.base
                    font.weight: Font.Medium
                    font.letterSpacing: Style.letterSpacing
                    ToolTip.visible: repoHover.hovered && truncated
                    ToolTip.text: Style.shortPath(repo.root)
                    HoverHandler { id: repoHover }
                }
                TagLabel {
                    visible: repo.root !== "" && repo.branch !== ""
                    text: repo.branch
                    tone: Style.dim
                    Layout.maximumWidth: 200
                    ToolTip.visible: branchHover.hovered
                    ToolTip.text: qsTr("Branch")
                    HoverHandler { id: branchHover }
                }
                Text {
                    visible: repo.files.length > 0
                    text: "<font color='%1'>+%2</font>  <font color='%3'>−%4</font>"
                          .arg(Style.addedBar).arg(repo.totalAdditions).arg(Style.removedBar).arg(repo.totalDeletions)
                    textFormat: Text.StyledText
                    font.family: Style.codeFont
                    font.pixelSize: Style.small
                    ToolTip.visible: countHover.hovered
                    ToolTip.text: qsTr("%1 lines added, %2 lines removed").arg(repo.totalAdditions).arg(repo.totalDeletions)
                    HoverHandler { id: countHover }
                }
                QuietButton {
                    compact: true
                    visible: pane.unstagedCount > 0
                    text: qsTr("Stage all")
                    onClicked: if (repo.stageAll()) win.toast(qsTr("Staged everything"))
                }
                QuietButton {
                    compact: true
                    visible: repo.stagedCount > 0 && pane.unstagedCount === 0
                    text: qsTr("Unstage all")
                    onClicked: if (repo.unstageAll()) win.toast(qsTr("Unstaged everything"))
                }
            }
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: 1
                color: Style.hairline
            }
        }

        // ---- Problems and empty states, in plain words.
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: repo.root === "" || repo.files.length === 0

            Column {
                anchors.centerIn: parent
                width: Math.min(parent.width - 2 * Style.pad, 440)
                spacing: Style.gap
                BodyText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    color: Style.dim
                    text: !win.folder ? qsTr("Pick a chat to see the changes in its folder.")
                        : repo.root === "" ? qsTr("This chat's files aren't in a git repository. The Work log shows what changed.")
                        : qsTr("No changes. Everything is committed.")
                }
                BodyText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    visible: repo.error !== "" && win.folder !== "" && repo.root !== ""
                    color: Style.faint
                    font.pixelSize: Style.small
                    text: repo.error + "  " + qsTr("Press Ctrl+R to try again.")
                }
            }
        }

        // ---- Files above, the selected file's diff below.
        SplitView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            orientation: Qt.Vertical
            visible: repo.root !== "" && repo.files.length > 0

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

            ListView {
                id: fileList
                SplitView.preferredHeight: Math.min(contentHeight + 8, pane.height * 0.36)
                SplitView.minimumHeight: Style.rowHeight * 2
                clip: true
                model: fileModel
                currentIndex: -1
                activeFocusOnTab: true
                keyNavigationEnabled: false
                boundsBehavior: Flickable.StopAtBounds
                highlightMoveDuration: 0
                ScrollBar.vertical: ScrollBar {}
                // The list settles its height after a selection; keep the
                // selected file in view when it does.
                onHeightChanged: if (currentIndex >= 0) pane.revealFile(currentIndex)
                // Height of a group heading, so revealFile can keep it in view.
                property real sectionHeight: 0

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_J || event.key === Qt.Key_Down || event.key === Qt.Key_BracketRight) {
                        pane.stepFile(1);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_K || event.key === Qt.Key_Up || event.key === Qt.Key_BracketLeft) {
                        pane.stepFile(-1);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_S || event.key === Qt.Key_Space) {
                        if (currentIndex >= 0)
                            pane.toggleStage(fileModel.get(currentIndex));
                        event.accepted = true;
                    } else if (event.key === Qt.Key_E) {
                        if (pane.selectedFile)
                            launcher.openInEditor(pane.selectedFile.absPath, 0);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_L) {
                        diff.focusRows();
                        event.accepted = true;
                    }
                }

                section.property: "group"
                section.delegate: Item {
                    required property string section
                    width: ListView.view.width
                    height: groupText.implicitHeight + 18
                    Component.onCompleted: ListView.view.sectionHeight = height
                    SectionLabel {
                        id: groupText
                        x: Style.pad
                        width: parent.width - 2 * Style.pad
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 6
                        text: parent.section
                    }
                }

                delegate: Rectangle {
                    id: fileRow
                    required property int index
                    required property string absPath
                    required property string path
                    required property string name
                    required property string dir
                    required property string status
                    required property bool inStaged
                    required property bool staged
                    required property bool unstaged
                    required property int additions
                    required property int deletions
                    readonly property bool selected: absPath === pane.selectedAbs
                    readonly property bool byClaude: transcript.touchedFiles.indexOf(absPath) >= 0

                    width: ListView.view.width
                    height: Math.max(Style.rowHeight + 8, fileCol.implicitHeight + 16)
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
                            fileList.currentIndex = fileRow.index;
                            pane.selectedAbs = fileRow.absPath;
                            fileList.forceActiveFocus();
                        }
                        onDoubleClicked: launcher.openInEditor(fileRow.absPath, 0)
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Style.pad
                        anchors.rightMargin: 8
                        spacing: 10

                        // Inked in for a new file; the word after the counts
                        // says what happened.
                        InkMark {
                            filled: fileRow.status === "added" || fileRow.status === "untracked"
                            tone: Style.statusColor(fileRow.status)
                        }

                        ColumnLayout {
                            id: fileCol
                            Layout.fillWidth: true
                            spacing: 0
                            Text {
                                Layout.fillWidth: true
                                text: fileRow.name
                                elide: Text.ElideMiddle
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
                                elide: Text.ElideMiddle
                                color: Style.faint
                                font.family: Style.uiFont
                                font.pixelSize: Style.small
                                font.letterSpacing: Style.letterSpacing
                            }
                        }

                        TagLabel {
                            visible: fileRow.byClaude
                            text: qsTr("Claude")
                            tone: Style.dim
                            ToolTip.visible: claudeHover.hovered
                            ToolTip.text: qsTr("Changed in this chat")
                            HoverHandler { id: claudeHover }
                        }

                        Text {
                            text: ["<font color='%1'>%2</font>".arg(Style.statusColor(fileRow.status)).arg(Style.statusWord(fileRow.status)),
                                   fileRow.additions > 0 ? "<font color='%1'>+%2</font>".arg(Style.addedBar).arg(fileRow.additions) : "",
                                   fileRow.deletions > 0 ? "<font color='%1'>−%2</font>".arg(Style.removedBar).arg(fileRow.deletions) : ""]
                                  .filter(x => x).join(" ")
                            textFormat: Text.StyledText
                            font.family: Style.codeFont
                            font.pixelSize: Style.small
                        }

                        QuietButton {
                            compact: true
                            primary: false
                            text: fileRow.inStaged ? qsTr("Unstage") : qsTr("Stage")
                            ToolTip.visible: hovered
                            ToolTip.delay: 600
                            ToolTip.text: fileRow.inStaged ? qsTr("Move back to “Not staged yet”") : qsTr("Move to “Ready to commit”")
                            onClicked: {
                                const path = fileRow.path, name = fileRow.name;
                                if (fileRow.inStaged) {
                                    if (repo.unstage(path))
                                        win.toast(qsTr("Unstaged %1").arg(name));
                                } else if (repo.stage(path)) {
                                    win.toast(qsTr("Staged %1").arg(name));
                                }
                            }
                        }
                    }
                }
            }

            DiffView {
                id: diff
                SplitView.fillHeight: true
                SplitView.minimumHeight: Style.rowHeight * 3
                file: pane.selectedFile
                onNextFile: pane.stepFile(1)
                onPreviousFile: pane.stepFile(-1)
                onToggleStage: pane.toggleStage(pane.selectedFile)
            }
        }

        // ---- Commit box.
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: commitCol.implicitHeight + 20
            visible: repo.root !== "" && (repo.files.length > 0 || message.text !== "")
            color: Style.panel
            Rectangle {
                width: parent.width
                height: 1
                color: Style.hairline
            }

            ColumnLayout {
                id: commitCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Style.pad
                anchors.rightMargin: 10
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    ScrollView {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(Math.max(message.implicitHeight, Style.rowHeight + 8), Style.base * 7)
                        TextArea {
                            id: message
                            placeholderText: qsTr("What did you change?")
                            wrapMode: TextEdit.Wrap
                            font.family: Style.uiFont
                            font.pixelSize: Style.base
                            font.letterSpacing: Style.letterSpacing
                            // One ruled line, like the message box.
                            background: Item {
                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    height: 1
                                    color: message.activeFocus ? theme.accent : Style.line
                                }
                            }
                            Keys.onPressed: event => {
                                if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                        && (event.modifiers & Qt.ControlModifier)) {
                                    commitButton.clicked();
                                    event.accepted = true;
                                }
                            }
                        }
                    }
                    QuietButton {
                        id: commitButton
                        Layout.alignment: Qt.AlignBottom
                        Layout.bottomMargin: 4
                        primary: true
                        enabled: repo.stagedCount > 0 && message.text.trim() !== ""
                        text: qsTr("Commit (%n files)", "", repo.stagedCount)
                        ToolTip.visible: hovered
                        ToolTip.text: "Ctrl+Enter"
                        onClicked: {
                            if (!enabled)
                                return;
                            // The message stays until git says the commit worked.
                            if (repo.commit(message.text.trim()))
                                message.text = "";
                        }
                    }
                }
                Text {
                    Layout.fillWidth: true
                    visible: repo.stagedCount === 0
                    text: qsTr("Stage the files you want to commit first.")
                    color: Style.faint
                    wrapMode: Text.Wrap
                    font.family: Style.uiFont
                    font.pixelSize: Style.small
                    font.letterSpacing: Style.letterSpacing
                }
            }
        }
    }
}
