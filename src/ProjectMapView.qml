import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// The project as a map. Folders are blocks, sized by how many files they
// hold. Each chat working here is a marker with its name and state shape,
// and it glides to the file it is reading or editing. Files this chat
// changed carry a mark and their +/- lines. One sentence on top says what
// is happening, in plain words.
//
// Replay (r) plays the open chat's steps on the map: a marker moves file
// to file, with the step's words and any picture beside it. Space plays
// and pauses, ← → step, Esc leaves.
//
// Keyboard first: j k or ↑ ↓ pick a file, t tells the open chat about it,
// o opens it in your editor, Esc clears.
FocusScope {
    id: view
    property bool big: false
    signal bigRequested(bool on)

    readonly property string root: (transcript.cwd || win.folder || "").replace(/\/+$/, "")
    readonly property string projectName: Style.fileName(root)
    readonly property bool calm: Style.settings.reduceMotion
    onRootChanged: projectMap.root = root
    Component.onCompleted: projectMap.root = root

    // ---- What happens here ----------------------------------------------

    // Chats working or waiting in this project, each with where it is.
    readonly property var agents: {
        const out = [];
        for (const s of sessions.sessions) {
            const state = Style.chatState(s);
            if (state !== "working" && state !== "waiting")
                continue;
            if (!(s.cwd === root || (s.cwd || "").startsWith(root + "/")))
                continue;
            out.push({ id: s.id, number: out.length + 1, state: state, path: s.filePath || "",
                       doing: s.doing || "", name: Style.shortTitle(s.title || qsTr("A chat")) });
        }
        return out;
    }
    // Files this chat changed: path -> {added, removed}.
    readonly property var touched: {
        const out = {};
        for (const f of transcript.fileSummary)
            out[f.path] = { added: f.added || 0, removed: f.removed || 0 };
        return out;
    }
    // While replaying: files changed up to the current step.
    readonly property var replayTouched: {
        const out = {};
        for (let i = 0; i <= replay.at && i < replay.steps.length; ++i) {
            const s = replay.steps[i];
            if (s.kind !== "edit" || !s.path || s.isError)
                continue;
            const t = out[s.path] || { added: 0, removed: 0 };
            out[s.path] = { added: t.added + s.added, removed: t.removed + s.removed };
        }
        return out;
    }
    readonly property var marks: replay.on ? replayTouched : touched
    readonly property string sentence: {
        if (!root)
            return qsTr("Open a chat to see its project.");
        if (replay.on) {
            const s = replay.steps[replay.at];
            return s ? qsTr("Replay, step %1 of %2: %3").arg(replay.at + 1).arg(replay.steps.length).arg(s.words)
                     : qsTr("This chat has no steps to replay yet.");
        }
        const parts = [];
        const waiting = agents.filter(a => a.state === "waiting");
        const working = agents.filter(a => a.state !== "waiting");
        // What needs you comes first.
        if (waiting.length === 1)
            parts.push(qsTr("“%1” needs your OK.").arg(waiting[0].name));
        else if (waiting.length > 1)
            parts.push(qsTr("%n chats need your OK.", "", waiting.length));
        if (working.length > 0) {
            parts.push(qsTr("%n chats working in %1.", "", working.length).arg(projectName));
            const first = working.find(a => a.doing);
            if (first)
                parts.push(qsTr("“%1” is %2.").arg(first.name).arg(first.doing.charAt(0).toLowerCase() + first.doing.slice(1)));
        } else if (waiting.length === 0) {
            parts.push(qsTr("No chats working in %1 right now.").arg(projectName));
        }
        const n = Object.keys(touched).length;
        if (n > 0 && agents.length === 0)
            parts.push(qsTr("This chat changed %n files.", "", n));
        return parts.join(" ");
    }

    // ---- Which files show in each block ---------------------------------

    readonly property int rowHeight: Math.round(Style.small * 1.75)
    readonly property int headerHeight: Math.round(Style.base * 2.1)
    property int layoutTick: 0
    // Files that matter come first: an agent is on it, it was changed, or
    // it is picked; then the rest by name.
    function important(path) {
        if (path === selected)
            return 0;
        if (agents.some(a => a.path === path) || (replay.on && replay.path === path))
            return 1;
        if (marks[path])
            return 2;
        return 3;
    }
    function rowsFor(i, capacity) {
        const block = projectMap.blocks[i];
        if (!block)
            return { files: [], more: 0 };
        let files = block.files.slice();
        // Files an agent is on that the block didn't list (past the cap).
        for (const a of agents)
            if (a.path && projectMap.blockOf(a.path) === i && files.indexOf(a.path) < 0)
                files.push(a.path);
        files.sort((a, b) => important(a) - important(b) || (a < b ? -1 : a > b ? 1 : 0));
        if (files.length <= capacity)
            return { files: files, more: block.count - files.length };
        const shown = files.slice(0, Math.max(0, capacity - 1));
        return { files: shown, more: block.count - shown.length };
    }
    function capacityOf(block) {
        return Math.max(0, Math.floor((block.h * mapArea.height - headerHeight - 10) / rowHeight));
    }
    // Where a file sits on the map (its row, or its block's header).
    function pointOf(path) {
        const i = path ? projectMap.blockOf(path) : -1;
        const block = projectMap.blocks[i];
        if (!block)
            return null;
        const rows = rowsFor(i, capacityOf(block)).files;
        const at = rows.indexOf(path);
        const x = block.x * mapArea.width + 10;
        // + 3: blocks are inset 3 px (see the block delegate).
        const y = block.y * mapArea.height + 3 + (at >= 0 ? headerHeight + at * rowHeight + rowHeight / 2 : headerHeight / 2);
        return { x: x, y: y, width: block.w * mapArea.width - 20 };
    }

    // ---- Picking a file, and acting on it --------------------------------

    property string selected: ""
    // Every shown file in reading order, for j and k.
    function shownFiles() {
        const out = [];
        for (let i = 0; i < projectMap.blocks.length; ++i)
            for (const f of rowsFor(i, capacityOf(projectMap.blocks[i])).files)
                out.push(f);
        return out;
    }
    function pick(step) {
        const all = shownFiles();
        if (!all.length)
            return;
        const at = all.indexOf(selected);
        selected = all[at < 0 ? (step > 0 ? 0 : all.length - 1) : Math.max(0, Math.min(all.length - 1, at + step))];
    }
    function relative(path) {
        return path.startsWith(root + "/") ? path.slice(root.length + 1) : path;
    }
    function tell() {
        if (!selected)
            return;
        if (!transcript.sessionId) {
            win.toast(qsTr("Open a chat first, so I know who to tell."));
            return;
        }
        tellBox.text = qsTr("Look at %1: ").arg(relative(selected));
        tellBox.forceActiveFocus();
        tellBox.cursorPosition = tellBox.length;
    }
    function sendTell() {
        const text = tellBox.text.trim();
        if (!text)
            return;
        chatPane.sendText(text);
        tellBox.text = "";
        view.forceActiveFocus();
    }
    // Starts the replay paused at step `at` (screenshots, tests).
    function startReplay(at) {
        replay.start();
        replay.playing = false;
        replay.at = Math.max(0, Math.min(replay.steps.length - 1, at || 0));
    }
    // Esc from the window: leave the replay, then the pick. False when
    // there was nothing to leave.
    function leave() {
        if (tellBox.text !== "") {
            tellBox.text = "";
            view.forceActiveFocus();
            return true;
        }
        if (replay.on) {
            replay.stop();
            return true;
        }
        if (selected !== "") {
            selected = "";
            return true;
        }
        return false;
    }
    function openSelected() {
        if (selected && !launcher.openInEditor(selected))
            win.toast(qsTr("Couldn't open your editor."));
    }

    // ---- Replay ---------------------------------------------------------

    QtObject {
        id: replay
        property bool on: false
        property bool playing: false
        property var steps: []
        property int at: 0
        readonly property var step: steps[at] || null
        readonly property string path: step && step.path ? step.path : ""
        function start() {
            steps = transcript.replaySteps();
            at = 0;
            on = true;
            playing = steps.length > 1;
        }
        function stop() {
            on = false;
            playing = false;
        }
        function go(step) {
            playing = false;
            at = Math.max(0, Math.min(steps.length - 1, at + step));
        }
    }
    Timer {
        // A whole chat in about 20 seconds, never faster than people read.
        interval: Math.max(400, Math.min(1500, Math.round(20000 / Math.max(1, replay.steps.length))))
        repeat: true
        running: replay.playing && view.visible
        onTriggered: {
            if (replay.at >= replay.steps.length - 1)
                replay.playing = false;
            else
                replay.at++;
        }
    }

    Keys.onPressed: event => {
        if (tellBox.activeFocus)
            return;
        const k = event.key;
        if (replay.on && (k === Qt.Key_Space)) {
            if (replay.at >= replay.steps.length - 1)
                replay.at = 0;
            replay.playing = !replay.playing;
        } else if (replay.on && (k === Qt.Key_Left || k === Qt.Key_H)) {
            replay.go(-1);
        } else if (replay.on && (k === Qt.Key_Right || k === Qt.Key_L)) {
            replay.go(1);
        } else if (k === Qt.Key_J || k === Qt.Key_Down) {
            pick(1);
        } else if (k === Qt.Key_K || k === Qt.Key_Up) {
            pick(-1);
        } else if (k === Qt.Key_T || k === Qt.Key_Return || k === Qt.Key_Enter) {
            tell();
        } else if (k === Qt.Key_O) {
            openSelected();
        } else if (k === Qt.Key_R) {
            replay.on ? replay.stop() : replay.start();
        } else if (k === Qt.Key_Escape && (replay.on || selected)) {
            if (replay.on)
                replay.stop();
            else
                selected = "";
        } else {
            return;
        }
        event.accepted = true;
    }

    Rectangle {
        anchors.fill: parent
        color: Style.window
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Style.pad
        spacing: Style.gap

        // One plain sentence: what the map shows right now.
        RowLayout {
            Layout.fillWidth: true
            spacing: Style.gap
            BodyText {
                Layout.fillWidth: true
                text: view.sentence
                color: Style.text
                font.pixelSize: Math.round(Style.base * 1.15)
                maximumLineCount: 2
                elide: Text.ElideRight
            }
            QuietButton {
                compact: true
                text: replay.on ? qsTr("Live (r)") : qsTr("▶ Replay (r)")
                ToolTip.visible: hovered
                ToolTip.text: replay.on ? qsTr("Back to the live map") : qsTr("Play this chat's steps on the map")
                onClicked: replay.on ? replay.stop() : replay.start()
            }
            QuietButton {
                compact: true
                text: view.big ? qsTr("Close (Esc)") : qsTr("Big view (G)")
                onClicked: view.bigRequested(!view.big)
            }
        }

        // What the marks mean: the very shapes the map draws, with words.
        Flow {
            Layout.fillWidth: true
            spacing: Style.gap * 1.5
            component Key: Row {
                property alias text: keyText.text
                default property alias shape: shapeSlot.data
                spacing: 5
                Item {
                    id: shapeSlot
                    width: childrenRect.width
                    height: keyText.height
                }
                Text {
                    id: keyText
                    color: Style.dim
                    font.family: Style.uiFont
                    font.pixelSize: Style.small
                }
            }
            Key {
                text: qsTr("working")
                InkSpinner {
                    anchors.verticalCenter: parent.verticalCenter
                    running: false
                    size: Math.round(Style.small * 0.95)
                    color: Style.text
                }
            }
            Key {
                text: qsTr("needs your OK")
                InkMark {
                    anchors.verticalCenter: parent.verticalCenter
                    filled: true
                    tone: theme.attention
                    size: Math.round(Style.small * 0.75)
                }
            }
            Key {
                text: qsTr("changed, with lines +added −removed")
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "●"
                    color: Style.text
                    font.pixelSize: Style.small
                }
            }
            Text {
                visible: projectMap.truncated
                text: qsTr("showing the first %1 files").arg(projectMap.fileCount)
                color: Style.dim
                font.family: Style.uiFont
                font.pixelSize: Style.small
            }
        }

        // ---- The map ---------------------------------------------------
        Item {
            id: mapArea
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            onWidthChanged: if (height > 0) projectMap.aspect = width / height
            onHeightChanged: if (height > 0) projectMap.aspect = width / height

            BodyText {
                anchors.centerIn: parent
                visible: projectMap.blocks.length === 0
                color: Style.dim
                text: projectMap.loading ? qsTr("Reading files…")
                    : view.root ? qsTr("No files found in %1.").arg(Style.shortPath(view.root)) : qsTr("Open a chat to see its project.")
            }

            Repeater {
                model: projectMap.blocks
                delegate: Rectangle {
                    id: block
                    required property var modelData
                    required property int index
                    readonly property int capacity: view.capacityOf(modelData)
                    readonly property var rows: (view.agents, view.marks, view.selected, replay.path,
                                                 view.rowsFor(index, capacity))
                    readonly property bool busy: view.agents.some(a => a.path && projectMap.blockOf(a.path) === index)
                    x: modelData.x * mapArea.width + 3
                    y: modelData.y * mapArea.height + 3
                    width: modelData.w * mapArea.width - 6
                    height: modelData.h * mapArea.height - 6
                    radius: Style.radius
                    color: busy ? Qt.tint(Style.panel, Style.tint(theme.accent, 0.08)) : Style.panel
                    border.width: 1
                    border.color: busy ? Style.tint(theme.accent, 0.6) : Style.line
                    clip: true

                    // The folder's name and size.
                    RowLayout {
                        id: header
                        x: 8
                        width: parent.width - 16
                        height: view.headerHeight
                        spacing: 6
                        Text {
                            Layout.fillWidth: true
                            text: block.modelData.label
                            elide: Text.ElideMiddle
                            color: Style.text
                            font.family: Style.uiFont
                            font.pixelSize: Style.base
                            font.weight: Font.DemiBold
                        }
                        Text {
                            text: block.modelData.count
                            color: Style.dim
                            font.family: Style.uiFont
                            font.pixelSize: Style.small
                        }
                    }

                    // Its files, as many as fit; the rest as a count.
                    Column {
                        x: 4
                        y: view.headerHeight
                        width: parent.width - 8
                        Repeater {
                            model: block.rows.files
                            delegate: Rectangle {
                                id: fileRow
                                required property string modelData
                                readonly property var mark: view.marks[modelData]
                                readonly property bool picked: modelData === view.selected
                                readonly property bool replayHere: replay.on && modelData === replay.path
                                // A marker sits at the row's right end: keep the
                                // name and counts clear of it.
                                readonly property bool markerHere: replayHere || (!replay.on && view.agents.some(a => a.path === modelData))
                                width: parent.width
                                height: view.rowHeight
                                radius: 3
                                color: picked ? Style.selected : fileHover.hovered ? Style.hover : "transparent"
                                border.width: picked ? 1 : 0
                                border.color: theme.accent
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 4
                                    anchors.rightMargin: fileRow.markerHere ? Math.max(60, fileRow.width * 0.5) + 8 : 4
                                    spacing: 6
                                    Text {
                                        text: fileRow.mark ? "●" : ""
                                        color: Style.text
                                        font.pixelSize: Style.small
                                        Layout.preferredWidth: Style.small
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: view.relative(fileRow.modelData).slice(block.modelData.dir && block.modelData.dir !== "…" ? block.modelData.dir.length + 1 : 0)
                                        elide: Text.ElideMiddle
                                        color: fileRow.mark || fileRow.picked || fileRow.replayHere ? Style.text : Style.dim
                                        font.family: Style.codeFont
                                        font.pixelSize: Style.small
                                        font.weight: fileRow.mark ? Font.DemiBold : Font.Normal
                                    }
                                    Text {
                                        visible: !!fileRow.mark
                                        text: fileRow.mark ? "+" + fileRow.mark.added + " −" + fileRow.mark.removed : ""
                                        color: Style.dim
                                        font.family: Style.codeFont
                                        font.pixelSize: Style.small
                                    }
                                }
                                HoverHandler { id: fileHover; cursorShape: Qt.PointingHandCursor }
                                TapHandler {
                                    onTapped: {
                                        view.selected = fileRow.modelData;
                                        view.forceActiveFocus();
                                    }
                                    onDoubleTapped: view.openSelected()
                                }
                            }
                        }
                        Text {
                            visible: block.rows.more > 0 && block.capacity > 0
                            leftPadding: 4 + Style.small + 6
                            height: view.rowHeight
                            verticalAlignment: Text.AlignVCenter
                            text: qsTr("and %1 more").arg(block.rows.more)
                            color: Style.faint
                            font.family: Style.uiFont
                            font.pixelSize: Style.small
                        }
                    }
                }
            }

            // ---- Agents: a marker per chat, gliding to its file ----------
            Repeater {
                model: replay.on ? [] : view.agents
                delegate: AgentMarker {
                    required property var modelData
                    required property int index
                    agent: modelData
                    // Several on one file stack a little, so each stays readable.
                    offset: index * 6
                    point: (view.layoutTick, projectMap.blocks, view.marks, view.selected, view.pointOf(modelData.path))
                    calm: view.calm
                }
            }
            // While replaying, one marker walks the chat's steps.
            AgentMarker {
                visible: replay.on && !!replay.step
                agent: ({ number: "▶", state: "working", name: qsTr("Replay"), path: replay.path })
                point: (view.layoutTick, projectMap.blocks, view.pointOf(replay.path)) || { x: 12, y: 12, width: 100 }
                calm: view.calm
                spinning: false
            }
        }

        // ---- Replay: the timeline, the step, its picture ------------------
        ColumnLayout {
            Layout.fillWidth: true
            visible: replay.on
            spacing: 4
            RowLayout {
                Layout.fillWidth: true
                spacing: Style.gap
                QuietButton {
                    compact: true
                    text: replay.playing ? qsTr("❚❚ Pause") : qsTr("▶ Play")
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("Space")
                    onClicked: {
                        if (replay.at >= replay.steps.length - 1)
                            replay.at = 0;
                        replay.playing = !replay.playing;
                    }
                }
                Slider {
                    id: scrub
                    Layout.fillWidth: true
                    from: 0
                    to: Math.max(1, replay.steps.length - 1)
                    stepSize: 1
                    snapMode: Slider.SnapAlways
                    value: replay.at
                    onMoved: {
                        replay.playing = false;
                        replay.at = Math.round(value);
                    }
                }
                Text {
                    text: replay.steps.length ? qsTr("%1 / %2").arg(replay.at + 1).arg(replay.steps.length) : ""
                    color: Style.dim
                    font.family: Style.uiFont
                    font.pixelSize: Style.small
                    font.features: { "tnum": 1 }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Style.gap
                BodyText {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    text: replay.step ? (replay.step.kind === "prompt" ? qsTr("You asked: “%1”").arg(replay.step.words)
                                         : replay.step.words + (replay.step.kind === "edit" && !replay.step.isError
                                            ? "  (+%1 −%2)".arg(replay.step.added).arg(replay.step.removed) : "")
                                           + (replay.step.isError ? "  " + qsTr("(it failed)") : ""))
                                      : ""
                    color: Style.text
                    maximumLineCount: 3
                    elide: Text.ElideRight
                }
                ImageStrip {
                    Layout.alignment: Qt.AlignTop
                    paths: replay.step ? replay.step.images : []
                    thumbHeight: Math.round(Style.base * 6)
                    showNames: false
                    onOpened: path => win.showImage(path)
                }
            }
            Text {
                Layout.fillWidth: true
                text: qsTr("Space play or pause  ·  ← → step  ·  r or Esc back to live")
                color: Style.faint
                font.family: Style.uiFont
                font.pixelSize: Style.small
            }
        }

        // ---- The picked file: tell the chat, or open it ------------------
        RowLayout {
            Layout.fillWidth: true
            visible: view.selected !== ""
            spacing: Style.gap
            Text {
                text: view.relative(view.selected)
                elide: Text.ElideMiddle
                Layout.maximumWidth: view.width * 0.35
                color: Style.text
                font.family: Style.codeFont
                font.pixelSize: Style.small
            }
            TextField {
                id: tellBox
                Layout.fillWidth: true
                // Name the chat, so it is clear who hears it.
                placeholderText: transcript.title ? qsTr("t: tell “%1” about this file").arg(Style.shortTitle(transcript.title)) : qsTr("t: tell the open chat about this file")
                font.family: Style.uiFont
                font.pixelSize: Style.base
                Keys.onReturnPressed: view.sendTell()
                Keys.onEnterPressed: view.sendTell()
                Keys.onEscapePressed: {
                    text = "";
                    view.forceActiveFocus();
                }
            }
            QuietButton {
                compact: true
                text: tellBox.text.trim() ? qsTr("Send") : qsTr("Tell it (t)")
                onClicked: tellBox.text.trim() ? view.sendTell() : view.tell()
            }
            QuietButton {
                compact: true
                text: qsTr("Open (o)")
                onClicked: view.openSelected()
            }
        }
        Text {
            Layout.fillWidth: true
            visible: view.activeFocus && !replay.on && view.selected === ""
            text: qsTr("j k pick a file  ·  t tell the chat about it  ·  o open it  ·  r replay  ·  G big view")
            color: Style.faint
            font.family: Style.uiFont
            font.pixelSize: Style.small
        }
    }
}
