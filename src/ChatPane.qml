import QtCore
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// The open chat, live, with a box to write the next message.
Rectangle {
    id: pane
    objectName: "chatPane"
    color: Style.window

    readonly property bool activeFocusInside: list.activeFocus || composer.activeFocus
    readonly property bool hasChat: transcript.file !== ""
    // True while the Bypass question or the mode menu is open, so the
    // window can treat them like its other overlays.
    readonly property bool dialogOpen: bypassDialog.visible || modeMenu.visible || modelPicker.menuOpen || effortPicker.menuOpen
    // Text column width: about 72 characters, so lines stay easy to follow.
    readonly property int columnWidth: Math.min(width - 2 * Style.pad, Math.round(metrics.averageCharacterWidth * 72) + 2 * Style.pad)

    // Unsent text per chat ("" key for a new chat), so switching chats or a
    // failed send never loses what was typed.
    property var drafts: ({})
    property string draftKey: transcript.sessionId

    property int liveTick: 0
    Connections {
        target: sessions
        function onChanged() { pane.liveTick++ }
    }
    readonly property var live: (liveTick, steering.requests, chat.runningIds,
                                 pane.hasChat && !transcript.isAgent ? sessions.find(transcript.sessionId) : ({}))
    readonly property string liveView: live && live.id ? Style.chatState(live) : ""
    readonly property bool ownedHere: (chat.runningIds || []).indexOf(transcript.sessionId) >= 0
    // Open in a terminal (a claude Vigil didn't start), not here. Vigil
    // never starts a second copy of it: Stop and Tell it go through the
    // hook, and everything else is answered in the terminal.
    readonly property bool inTerminal: !!(live && live.inTerminal)
    readonly property bool terminalWorking: inTerminal && liveView === "working"
    readonly property var request: live && live.id ? (steering.requests || {})[live.id] || null : null
    readonly property bool canAnswer: liveView === "waiting" && !!request
    // Without the hook nothing can reach it from here: the box gives way
    // to one line saying to answer in the terminal.
    readonly property bool answerInTerminal: inTerminal && !steering.installed
    // With the hook, a note reaches it only at its next step. At its prompt,
    // or asking in the terminal, it has no next step yet.
    readonly property bool noteCantLand: inTerminal && steering.installed && !terminalWorking && !canAnswer
    property int noteTick: 0
    readonly property var note: (noteTick, inTerminal ? steering.pending(transcript.sessionId) : ({}))

    // The same letters as on the board, while reading the chat (not typing).
    function chatKey(k) {
        if (k === Qt.Key_S && (pane.terminalWorking || chat.running)) {
            if (pane.terminalWorking) {
                if (steering.installed)
                    pane.stopTerminal();
                else
                    win.toast(qsTr("Turn on Stop and Tell it for terminal chats first (above the box)."));
            } else {
                chat.stopSession(transcript.sessionId);
            }
            return true;
        }
        if (k === Qt.Key_A && pane.canAnswer) {
            win.toast(steering.allow(transcript.sessionId) ? qsTr("Allowed") : qsTr("Too late. Answer it in its terminal."));
            return true;
        }
        if (k === Qt.Key_D && pane.canAnswer) {
            win.toast(steering.deny(transcript.sessionId, "") ? qsTr("Denied") : qsTr("Too late. Answer it in its terminal."));
            return true;
        }
        if (k === Qt.Key_F && (pane.inTerminal || pane.liveView === "waiting")) {
            pane.showTerminal();
            return true;
        }
        if (k === Qt.Key_T && pane.answerInTerminal) {
            win.toast(qsTr("This chat is open in a terminal. Answer there."));
            return true;
        }
        if (k === Qt.Key_T) {
            composer.forceActiveFocus();
            return true;
        }
        return false;
    }

    function showTerminal() {
        if (!launcher.focusTerminal(pane.live.pid || 0))
            win.toast(qsTr("Couldn't find its window. In tmux, switch to it there."));
    }
    // "Open in terminal": a chat already open in one is brought forward,
    // never opened a second time.
    function openInTerminal() {
        if (pane.inTerminal)
            pane.showTerminal();
        else
            launcher.resumeInTerminal(transcript.sessionId, transcript.cwd || win.folder, chat.claudePath);
    }
    // Words for a chat open in a terminal. Never `claude --resume`, which
    // would start a second copy beside it (issue #14). Returns true when the
    // words went somewhere, so the box can be cleared.
    function sendToTerminal(text) {
        if (!text)
            return false;
        if (!steering.installed) {
            win.toast(qsTr("This chat is open in a terminal. Answer there."));
            return false;
        }
        if (pane.terminalWorking) {
            steering.steer(transcript.sessionId, text);
            noteTick++;
            win.toast(qsTr("Claude gets it at its next step"));
            return true;
        }
        if (pane.canAnswer) {
            const ok = steering.deny(transcript.sessionId, text);
            win.toast(ok ? qsTr("Denied") : qsTr("Too late. Answer it in its terminal."));
            return ok;
        }
        // At its prompt: a note can't reach it, so hand the words over by
        // hand, with the terminal brought forward.
        launcher.copy(text);
        win.toast(launcher.focusTerminal(pane.live.pid || 0)
                  ? qsTr("Copied. Paste it in the terminal.")
                  : qsTr("Copied. Couldn't find its window, so paste it in its terminal."));
        return true;
    }

    function stopTerminal() {
        steering.stop(transcript.sessionId);
        noteTick++;
        win.toast(qsTr("Claude stops at its next step"));
    }

    function focusList() { list.forceActiveFocus() }
    function focusComposer() { composer.forceActiveFocus() }
    function showRow(row) { wheelArea.glide.stop(); stick = false; list.positionViewAtIndex(row, ListView.Center) }

    property string previousKey: ""
    onDraftKeyChanged: {
        // A brand-new chat just got its id: keep whatever is in the box.
        if (previousKey !== "" || drafts[draftKey] !== undefined)
            composer.text = drafts[draftKey] || "";
        previousKey = draftKey;
    }

    // Enter always sends and clears the box. While Claude is busy the
    // message waits its turn in the queue shown above the box.
    function send() {
        const text = composer.text.trim();
        if (!text && attachments.length === 0)
            return;
        if (text)
            remember(text);
        if (attachments.length === 0 && runCommand(text)) {
            composer.text = "";
            return;
        }
        if (!win.folder) {
            win.toast(qsTr("Pick a chat first, so I know which folder to work in."));
            return;
        }
        // Attached pictures and files go along as paths, which Claude opens
        // itself, the same way the CLI passes pasted images.
        let message = text;
        if (attachments.length > 0)
            message += (message ? "\n\n" : "") + attachments.map(p => qsTr("Attached file: %1").arg(p)).join("\n");
        if (inTerminal) {
            if (sendToTerminal(message)) {
                composer.text = "";
                attachments = [];
            }
            return;
        }
        composer.text = "";
        attachments = [];
        stick = true;
        chat.send(transcript.sessionId, win.folder, message);
        Qt.callLater(list.positionViewAtEnd);
    }
    // From elsewhere (the map): send `text` to this chat the way Enter in
    // the box would, so a working terminal chat gets it as Tell it.
    function sendText(text) {
        const keep = composer.text;
        composer.text = text;
        send();
        if (composer.text === "")
            composer.text = keep;
    }
    // Quick replies: one click sends a common answer.
    function quickSend(text) {
        if (!win.folder)
            return;
        if (pane.inTerminal) {
            pane.sendToTerminal(text);
            return;
        }
        stick = true;
        chat.send(transcript.sessionId, win.folder, text);
        Qt.callLater(list.positionViewAtEnd);
    }

    // ---- Pictures and files to send with the next message.
    // ---- Folding quiet steps. Commands, reads and searches change nothing,
    // and long runs of them bury the reply; three or more in a row fold
    // into one line. File edits always stay in view.
    readonly property int foldAt: 3
    property var openRuns: ({})
    property int foldTick: 0  // bumped when a step's result arrives
    Connections {
        target: transcript
        function onDataChanged() { pane.foldTick++ }
        function onLoaded() { pane.openRuns = {} }
    }
    // For screenshots: every folded run of steps open.
    function openAllRuns() {
        const o = {};
        for (let i = 0; i < transcript.count; ++i)
            if (isQuiet(i) && !isQuiet(i - 1))
                o[i] = true;
        openRuns = o;
    }
    function toggleRun(start) {
        const o = Object.assign({}, openRuns);
        o[start] = !o[start];
        openRuns = o;
    }
    function isQuiet(i) {
        if (i < 0 || i >= transcript.count)
            return false;
        const r = transcript.get(i);
        // A step with a picture (a screenshot) stays in view too.
        return r.kind === "tool" && !["Edit", "MultiEdit", "Write", "NotebookEdit", "Skill"].includes(r.tool)
               && !(r.images && r.images.length > 0);
    }
    // The run of quiet steps row i belongs to: its first row, its length, a
    // short summary and whether a step is still going. `count` and `tick`
    // are only there so bindings update when rows arrive or finish.
    function run(i, count, tick) {
        if (!isQuiet(i))
            return { start: i, length: 0, summary: "", working: false };
        let start = i;
        while (isQuiet(start - 1))
            start--;
        let end = i;
        while (isQuiet(end + 1))
            end++;
        let commands = 0, reads = 0, searches = 0, agents = 0, web = 0, other = 0, working = false;
        for (let j = start; j <= end; ++j) {
            const r = transcript.get(j);
            if (!r.done)
                working = true;
            const kind = ink.kindOf(r.tool);
            if (kind === "run")
                commands++;
            else if (r.tool === "Read")
                reads++;
            else if (kind === "read")
                searches++;
            else if (kind === "agent")
                agents++;
            else if (kind === "web")
                web++;
            else
                other++;
        }
        // Each part with its kind, so it shows in the kind's colour and shape.
        const parts = [];
        if (commands)
            parts.push({ kind: "run", text: qsTr("%n commands", "", commands) });
        if (reads)
            parts.push({ kind: "read", text: qsTr("read %n files", "", reads) });
        if (searches)
            parts.push({ kind: "read", text: qsTr("%n searches", "", searches) });
        if (agents)
            parts.push({ kind: "agent", text: qsTr("%n with helpers", "", agents) });
        if (web)
            parts.push({ kind: "web", text: qsTr("%n on the web", "", web) });
        if (other)
            parts.push({ kind: "other", text: qsTr("%n other steps", "", other) });
        const length = end - start + 1;
        return { start: start, length: length, working: working, parts: parts,
                 summary: qsTr("%n steps", "", length) + ": " + parts.map(p => p.text).join(" · ") };
    }

    // A helper agent's task, from the chat list, for the header.
    function agentTitle(file) {
        for (const s of sessions.sessions)
            for (const a of (s.agents || []))
                if (a.file === file)
                    return a.title;
        return qsTr("helper agent");
    }

    property var attachments: []
    function attach(path) {
        if (!path || attachments.includes(path))
            return;
        attachments = attachments.concat([path]);
    }
    function detach(index) {
        const a = attachments.slice();
        a.splice(index, 1);
        attachments = a;
    }
    function pasteImage() {
        const path = launcher.pasteImage();
        if (path) {
            attach(path);
            win.toast(qsTr("Picture added"));
            return true;
        }
        return false;
    }

    // ---- Like the CLI: Up/Down for earlier messages, /commands and
    // @-mentions of files, Esc to stop Claude.

    // Earlier messages, oldest first, kept between runs.
    property var history: []
    property int historyAt: -1          // -1: not browsing
    property string historyDraft: ""    // what was typed before browsing
    property bool settingText: false    // our own change, not typing
    Settings {
        id: historySettings
        category: "history"
        property string items: "[]"
        Component.onCompleted: {
            try {
                pane.history = JSON.parse(items);
            } catch (e) {
                pane.history = [];
            }
        }
    }
    function remember(text) {
        const h = history.filter(t => t !== text);
        h.push(text);
        while (h.length > 100)
            h.shift();
        history = h;
        historySettings.items = JSON.stringify(h);
        historyAt = -1;
    }
    // For screenshots: types `text` into the box as if you had.
    function typeForDemo(text) {
        composer.forceActiveFocus();
        setComposer(text);
        updateSuggestions();
    }
    function setComposer(text) {
        settingText = true;
        composer.text = text;
        composer.cursorPosition = composer.length;
        settingText = false;
    }
    // step -1: older, +1: newer. Returns whether it moved.
    function browse(step) {
        if (step < 0) {
            if (history.length === 0)
                return false;
            if (historyAt === -1) {
                historyDraft = composer.text;
                historyAt = history.length - 1;
            } else if (historyAt > 0) {
                historyAt--;
            } else {
                return true;
            }
            setComposer(history[historyAt]);
            return true;
        }
        if (historyAt === -1)
            return false;
        if (historyAt < history.length - 1) {
            historyAt++;
            setComposer(history[historyAt]);
        } else {
            historyAt = -1;
            setComposer(historyDraft);
        }
        return true;
    }

    // Commands handled here, like the CLI's. Anything else starting with
    // "/" goes to Claude, so custom commands and skills still work.
    readonly property var commands: [
        { name: "/new", args: false, hint: qsTr("Start a new chat in this folder") },
        { name: "/clear", args: false, hint: qsTr("Same as /new") },
        { name: "/stop", args: false, hint: qsTr("Stop Claude") },
        { name: "/auto", args: false, hint: qsTr("Auto mode") },
        { name: "/edits", args: false, hint: qsTr("Accept edits mode") },
        { name: "/plan", args: false, hint: qsTr("Plan mode: read and plan, change nothing") },
        { name: "/model", args: true, hint: qsTr("opus, sonnet, haiku or default") },
        { name: "/effort", args: true, hint: qsTr("low, medium, high, xhigh, max or default") },
        { name: "/terminal", args: false, hint: qsTr("Continue this chat in the terminal") },
        { name: "/help", args: false, hint: qsTr("Show all shortcuts") },
        { name: "/usage", args: false, hint: qsTr("How much you used Claude today and this week") },
        // These go to Claude as they are.
        { name: "/compact", args: false, pass: true, hint: qsTr("Sum up the chat so Claude has room again") }
    ]
    // Every skill Claude can use here (win.skills: this project's, yours,
    // Anthropic's and installed plugins'), and your own commands from
    // .claude/commands folders, read once per folder. Each carries a tag
    // saying whose it is: "yours" for the ones you wrote.
    property string ownFolder: ""
    property var ownSkills: null
    property var ownCommands: []
    function sourceTag(source, name) {
        switch (source) {
        case "yours": return qsTr("yours");
        case "project": return qsTr("this project");
        case "anthropic": return qsTr("Anthropic");
        case "plugin": return name.indexOf(":") > 0 ? name.split(":")[0] : qsTr("plugin");
        default: return "";
        }
    }
    function allCommands() {
        if (ownFolder !== win.folder || ownSkills !== win.skills) {
            ownFolder = win.folder;
            ownSkills = win.skills;
            const taken = n => commands.some(b => b.name === n);
            const skills = (win.skills || []).filter(k => !taken("/" + k.name))
                .map(k => ({ name: "/" + k.name, args: true, pass: true, hint: k.hint || "",
                             tag: sourceTag(k.source, k.name), own: !!k.custom }));
            // Commands (.claude/commands) that aren't skills too.
            const plain = launcher.claudeCommands(win.folder)
                .filter(c => !taken(c.name) && !skills.some(k => k.name === c.name))
                .map(c => ({ name: c.name, args: true, pass: true, hint: c.hint || "", tag: qsTr("command"), own: true }));
            ownCommands = skills.concat(plain);
        }
        return commands.concat(ownCommands);
    }
    signal helpRequested()
    function runCommand(text) {
        const parts = text.split(/\s+/);
        const name = parts[0].toLowerCase();
        const arg = (parts[1] || "").toLowerCase();
        switch (name) {
        case "/new":
        case "/clear":
            win.newChat();
            return true;
        case "/stop":
            chat.stop();
            return true;
        case "/auto":
            setMode("auto");
            win.toast(qsTr("Mode: Auto"));
            return true;
        case "/edits":
            setMode("acceptEdits");
            win.toast(qsTr("Mode: Accept edits"));
            return true;
        case "/plan":
            setMode("plan");
            win.toast(qsTr("Mode: Plan"));
            return true;
        case "/model": {
            const ok = ["opus", "sonnet", "haiku", "default", ""];
            if (!ok.includes(arg)) {
                win.toast(qsTr("Try /model opus, sonnet, haiku or default"));
                return true;
            }
            chat.model = arg === "default" ? "" : arg;
            win.toast(qsTr("Model: %1").arg(arg || qsTr("default")));
            return true;
        }
        case "/effort": {
            const ok = ["low", "medium", "high", "xhigh", "max", "default", ""];
            if (!ok.includes(arg)) {
                win.toast(qsTr("Try /effort low, medium, high, xhigh, max or default"));
                return true;
            }
            chat.effort = arg === "default" ? "" : arg;
            win.toast(qsTr("Effort: %1").arg(arg || qsTr("default")));
            return true;
        }
        case "/terminal":
            pane.openInTerminal();
            return true;
        case "/help":
            pane.helpRequested();
            return true;
        case "/usage":
            win.showUsage();
            return true;
        }
        return false;
    }

    // Suggestions shown above the box while typing "/" or "@".
    property var suggestions: []
    property int suggestAt: 0
    property bool suggestHidden: false  // Esc hides them until the next key
    // Where the @-word being completed starts, or -1.
    property int mentionStart: -1
    function updateSuggestions() {
        const text = composer.text;
        const before = text.slice(0, composer.cursorPosition);
        mentionStart = -1;
        let list = [];
        if (/^\/\S*$/.test(text)) {
            // Fuzzy: "/mkth" finds /omarchy-make-theme. Best match first;
            // with nothing typed yet, Vigil's own commands, then skills.
            const all = allCommands();
            list = all.map((c, i) => ({ c: c, i: i, score: launcher.fuzzyScore(text, c.name, c.hint) }))
                      .filter(m => m.score > 0)
                      .sort((a, b) => b.score - a.score || a.i - b.i)
                      .slice(0, 60)
                      .map(m => ({ kind: "command", label: m.c.name, hint: m.c.hint, args: m.c.args,
                                   pass: !!m.c.pass, tag: m.c.tag || "", own: !!m.c.own }));
        } else {
            const m = /(^|\s)@([^\s@]*)$/.exec(before);
            if (m && win.folder) {
                mentionStart = before.length - m[2].length - 1;
                list = repo.findFiles(win.folder, m[2], 8)
                           .map(f => ({ kind: "file", label: f, hint: "" }));
            }
        }
        suggestions = list;
        suggestAt = 0;
    }
    function acceptSuggestion(index) {
        const s = suggestions[index];
        if (!s)
            return;
        if (s.kind === "command") {
            if (s.args) {
                setComposer(s.label + " ");
            } else if (s.pass) {
                setComposer("");
                remember(s.label);
                quickSend(s.label);
            } else {
                setComposer("");
                remember(s.label);
                runCommand(s.label);
            }
        } else {
            const text = composer.text;
            const end = composer.cursorPosition;
            const insert = "@" + s.label + " ";
            settingText = true;
            composer.text = text.slice(0, mentionStart) + insert + text.slice(end);
            composer.cursorPosition = mentionStart + insert.length;
            settingText = false;
        }
        suggestions = [];
    }
    readonly property bool suggesting: suggestions.length > 0 && !suggestHidden && composer.activeFocus

    // Superwhisper types into the focused box, so focus ours first.
    function talk() {
        if (!voice.available)
            return;
        composer.forceActiveFocus();
        composer.cursorPosition = composer.length;
        voice.toggle();
    }
    Shortcut {
        sequence: "Ctrl+M"
        context: Qt.ApplicationShortcut
        enabled: voice.available && !win.overlayOpen
        onActivated: pane.talk()
    }

    // ---- Modes, like the CLI's Shift+Tab. Each has a mark and a word, so
    // the mode never rests on colour alone.
    readonly property var modes: [
        { value: "auto", mark: "", text: qsTr("Auto"), tip: qsTr("Claude decides what is safe to run.") },
        { value: "acceptEdits", mark: "⏵⏵\uFE0E", text: qsTr("Accept edits"), tip: qsTr("Claude edits files without asking.") },
        { value: "plan", mark: "⏸\uFE0E", text: qsTr("Plan"), tip: qsTr("Claude reads and makes a plan, but changes nothing.") },
        { value: "bypassPermissions", mark: "⚠\uFE0E", text: qsTr("Bypass"), tip: qsTr("Claude runs any command without asking.") }
    ]
    function modeInfo(value) {
        for (const m of modes)
            if (m.value === value)
                return m;
        return modes[0];
    }
    function modeLabel(value) {
        const m = modeInfo(value);
        return m.mark ? m.mark + " " + m.text : m.text;
    }
    function setMode(value) {
        if (value === "bypassPermissions" && chat.permissionMode !== value) {
            bypassDialog.open();
            return;
        }
        chat.permissionMode = value;
    }
    function askBypass() { setMode("bypassPermissions") }
    // Auto → Accept edits → Plan → Auto. Bypass is never one key away: it
    // is only in the menu, and asks first. From Bypass the next is Auto.
    function cycleMode() {
        const order = ["auto", "acceptEdits", "plan"];
        chat.permissionMode = order[(order.indexOf(chat.permissionMode) + 1) % order.length];
    }

    Shortcut {
        sequences: ["Shift+Tab", "Shift+Backtab"]
        context: Qt.ApplicationShortcut
        enabled: !win.overlayOpen && !bypassDialog.visible && !modeMenu.visible && (!win.typing || composer.activeFocus)
        onActivated: pane.cycleMode()
    }

    // The mode and model are remembered between runs.
    property bool settingsRestored: false
    Settings {
        id: chatSettings
        category: "chat"
        property string permissionMode: "auto"
        property string model: ""
        property string effort: ""
        property bool plainWords: false
        Component.onCompleted: {
            const mode = permissionMode;
            const m = model;
            const e = effort;
            chat.plainWords = plainWords;
            // Bypass is never switched on by itself at start: each run
            // begins in a mode that asks before risky commands.
            chat.permissionMode = mode === "bypassPermissions" ? "auto" : mode;
            chat.model = m;
            chat.effort = e;
            pane.settingsRestored = true;
        }
    }

    Connections {
        target: chat
        function onSettingsChanged() {
            if (!pane.settingsRestored)
                return;
            chatSettings.permissionMode = chat.permissionMode;
            chatSettings.model = chat.model;
            chatSettings.effort = chat.effort;
            chatSettings.plainWords = chat.plainWords;
        }
        function onFinished(ok) {
            if (ok && chat.queued.length === 0)
                win.toast(qsTr("Claude is done"));
        }
        // A message that could not even start comes back to the box, in
        // front of anything typed since.
        function onSendFailed(text) {
            composer.text = composer.text.trim() === "" ? text : text + "\n" + composer.text;
            composer.cursorPosition = composer.length;
        }
    }

    FontMetrics {
        id: metrics
        font.family: Style.uiFont
        font.pixelSize: Style.base
    }

    // Follow new rows while the user is at the bottom.
    property bool stick: true

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // ---- Top bar, one line: what this chat is, and where it runs.
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: Style.barHeight
            color: Style.panel

            RowLayout {
                id: topBar
                anchors.fill: parent
                anchors.leftMargin: Style.pad
                anchors.rightMargin: 8
                spacing: Style.gap

                QuietButton {
                    compact: true
                    text: qsTr("← Back to board")
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("Every chat, by what it needs from you (Esc)")
                    onClicked: win.showBoard()
                }
                QuietButton {
                    visible: !win.sidebarOpen && !win.narrow
                    compact: true
                    text: qsTr("Chats")
                    onClicked: win.setSidebar(true)
                }

                DecodeText {
                    id: titleText
                    Layout.fillWidth: true
                    Layout.minimumWidth: Style.base * 6
                    maximumLineCount: 1
                    ToolTip.visible: titleHover.hovered && (truncated || !crumbs.visible) && win.folder !== ""
                    ToolTip.text: value + "\n" + Style.shortPath(win.folder)
                    HoverHandler { id: titleHover }
                    value: !pane.hasChat ? qsTr("New chat")
                        : transcript.isAgent ? qsTr("Helper: %1").arg(pane.agentTitle(transcript.file))
                        : (transcript.title || qsTr("Untitled chat"))
                    elide: Text.ElideRight
                    color: Style.text
                    font.family: Style.uiFont
                    font.pixelSize: Style.title
                    font.weight: Font.Medium
                    font.letterSpacing: Style.letterSpacing
                }
                // The folder, only when there is room for it beside the title.
                PathCrumbs {
                    id: crumbs
                    Layout.maximumWidth: implicitWidth
                    path: win.folder
                    maxParts: 1
                    visible: win.folder !== "" && topBar.width > Style.base * 40
                    tip: qsTr("%1 — click to open a terminal here").arg(Style.shortPath(win.folder))
                    onSegmentClicked: dir => launcher.openTerminal(dir)
                }

                // Looking at a helper agent: say so, and offer the way back.
                QuietButton {
                    compact: true
                    visible: transcript.isAgent
                    text: qsTr("↑ Main chat")
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("This is a helper agent's work. Go back to the chat that started it.")
                    onClicked: win.openChat(transcript.parentFile, win.folder)
                }
                QuietButton {
                    compact: true
                    visible: pane.hasChat && !transcript.isAgent
                    text: pane.inTerminal ? qsTr("Show terminal") : qsTr("Open in terminal")
                    ToolTip.visible: hovered
                    ToolTip.text: pane.inTerminal ? qsTr("It is open in a terminal. Bring it forward (f).")
                                                  : qsTr("Continue this chat in the Claude Code CLI")
                    onClicked: pane.openInTerminal()
                }
                QuietButton {
                    compact: true
                    visible: pane.hasChat
                    text: qsTr("New chat")
                    onClicked: win.newChat()
                }
            }
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: 1
                color: Style.hairline
            }
        }

        // ---- Tokens: how full the context is, and how much the chat used.
        UsageLine {
            Layout.fillWidth: true
            Layout.preferredHeight: implicitHeight
        }

        // ---- The conversation. Drawn above the composer so the "Jump to
        // latest" pill can sit on the line between them.
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            z: 1

            ListView {
                id: list
                objectName: "chatList"
                anchors.fill: parent
                clip: true
                model: transcript
                spacing: 0
                activeFocusOnTab: true
                boundsBehavior: Flickable.StopAtBounds
                flickDeceleration: Style.flickDeceleration
                maximumFlickVelocity: Style.maxFlickVelocity
                topMargin: Style.pad
                bottomMargin: Style.pad
                // Rows keep their own open or folded state (thinking, tool
                // output), so they are not reused; a deep cache keeps long
                // chats smooth instead.
                reuseItems: false
                cacheBuffer: 1200
                ScrollBar.vertical: Style.CalmScrollBar {
                    onPressedChanged: if (!pressed) pane.stick = list.atBottom
                }

                readonly property bool atBottom: contentHeight <= height || contentY + height >= contentHeight + originY - 40

                // Stay put while reading older rows; follow only at the bottom.
                onMovementEnded: pane.stick = atBottom
                onCountChanged: if (pane.stick) Qt.callLater(list.positionViewAtEnd)
                onContentHeightChanged: if (pane.stick && !moving && !wheelArea.glide.running) Qt.callLater(list.positionViewAtEnd)

                Style.WheelArea {
                    id: wheelArea
                    flick: list
                    onScrolled: dy => {
                        if (dy < 0)
                            pane.stick = false;
                        else if (dy > 0)
                            pane.stick = Style.maxY(list) - (wheelArea.glide.running ? wheelArea.glide.to : list.contentY) < 40;
                    }
                }

                // Moves by `dy` with the same glide as the wheel.
                function scrollBy(dy) {
                    const y = Style.scrollBy(list, wheelArea.glide, dy, true);
                    pane.stick = Style.maxY(list) - y < 40;
                }
                function toEnd() {
                    wheelArea.glide.stop();
                    pane.stick = true;
                    list.positionViewAtEnd();
                }

                Connections {
                    target: transcript
                    function onLoaded() {
                        wheelArea.glide.stop();
                        pane.stick = true;
                        Qt.callLater(list.positionViewAtEnd);
                    }
                }

                Keys.onPressed: event => {
                    const k = event.key;
                    if (k === Qt.Key_J || k === Qt.Key_Down)
                        list.scrollBy(Style.wheelStep / 2);
                    else if (k === Qt.Key_K || k === Qt.Key_Up)
                        list.scrollBy(-Style.wheelStep / 2);
                    else if (k === Qt.Key_PageDown || k === Qt.Key_Space)
                        list.scrollBy(list.height * 0.85);
                    else if (k === Qt.Key_PageUp)
                        list.scrollBy(-list.height * 0.85);
                    else if (k === Qt.Key_Home) {
                        wheelArea.glide.stop();
                        pane.stick = false;
                        list.positionViewAtBeginning();
                    } else if (k === Qt.Key_End || (k === Qt.Key_G && (event.modifiers & Qt.ShiftModifier)))
                        list.toEnd();
                    else if (!pane.chatKey(k))
                        return;
                    event.accepted = true;
                }

                delegate: Item {
                    id: slot
                    required property var model
                    required property int index
                    width: ListView.view.width
                    // Runs of quiet steps fold into one line (see pane.run).
                    readonly property var run: pane.run(index, transcript.count, pane.foldTick)
                    readonly property bool folds: run.length >= pane.foldAt
                    readonly property bool open: folds && !!pane.openRuns[run.start]
                    readonly property bool showHeader: folds && run.start === index
                    readonly property bool showRow: !folds || open
                    height: (showHeader ? foldHeader.height + 4 : 0) + (showRow ? row.height : 0)

                    // "▸ 6 steps: 4 commands · read 2 files", click to open.
                    Rectangle {
                        id: foldHeader
                        visible: slot.showHeader
                        x: Math.max(Style.pad, Math.round((slot.width - width) / 2))
                        width: pane.columnWidth
                        height: Style.buttonHeight + 4
                        radius: Style.radiusSmall
                        color: "transparent"
                        border.width: foldMouse.containsMouse ? 1 : 0
                        border.color: Style.line
                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            x: 10
                            spacing: 8
                            InkSpinner {
                                visible: slot.run.working
                                running: visible
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Text {
                                text: (slot.open ? "▾  " : "▸  ") + qsTr("%n steps", "", slot.run.length) + ":"
                                color: Style.dim
                                font.family: Style.uiFont
                                font.pixelSize: Style.small
                                font.letterSpacing: Style.letterSpacing
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            // Each kind with its shape in its colour, then
                            // the words.
                            Repeater {
                                model: slot.showHeader ? (slot.run.parts || []) : []
                                delegate: Row {
                                    required property var modelData
                                    required property int index
                                    spacing: 5
                                    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                                    Text {
                                        visible: index > 0
                                        text: "·"
                                        color: Style.faint
                                        font.pixelSize: Style.small
                                    }
                                    Text {
                                        text: ink.glyphFor(modelData.kind)
                                        color: Style.kindTone(modelData.kind)
                                        font.family: Style.codeFont
                                        font.pixelSize: Style.small
                                    }
                                    Text {
                                        text: modelData.text
                                        color: Style.dim
                                        font.family: Style.uiFont
                                        font.pixelSize: Style.small
                                        font.letterSpacing: Style.letterSpacing
                                    }
                                }
                            }
                        }
                        MouseArea {
                            id: foldMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: pane.toggleRun(slot.run.start)
                        }
                    }

                    ChatRow {
                        id: row
                        visible: slot.showRow
                        y: slot.showHeader ? foldHeader.height + 4 : 0
                        x: Math.max(Style.pad, Math.round((slot.width - width) / 2))
                        width: pane.columnWidth
                        rowIndex: slot.index
                        kind: slot.model.kind || ""
                        body: slot.model.text || ""
                        tool: slot.model.tool || ""
                        summary: slot.model.summary || ""
                        filePath: slot.model.filePath || ""
                        oldText: slot.model.oldText || ""
                        newText: slot.model.newText || ""
                        result: slot.model.result || ""
                        isError: !!slot.model.isError
                        done: !!slot.model.done
                        images: slot.model.images || []
                        changes: slot.model.kind === "assistant"
                                 ? (transcript.count, pane.foldTick, transcript.turnChanges(slot.index, !chat.running && !pane.terminalWorking))
                                 : ({})
                    }
                }
            }

            // Empty states.
            BodyText {
                anchors.centerIn: parent
                width: Math.min(parent.width - 2 * Style.pad, pane.columnWidth)
                horizontalAlignment: Text.AlignHCenter
                color: Style.dim
                visible: list.count === 0
                text: !pane.hasChat && win.folder
                      ? qsTr("New chat in %1.\nWrite your first message below.").arg(Style.shortPath(win.folder))
                      : !pane.hasChat
                      ? qsTr("Pick a chat on the left, or start one in a terminal with `claude`.")
                      : qsTr("This chat has no messages yet.")
            }

        }

        // ---- Composer.
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: composerColumn.implicitHeight + 2 * Style.gap
            color: Style.panel
            Rectangle {
                width: parent.width
                height: 1
                color: Style.hairline
            }

            ColumnLayout {
                id: composerColumn
                width: Math.min(parent.width - 2 * Style.pad, pane.columnWidth)
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.gap

                // Working or asking in a terminal, not here.
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: pane.terminalWorking || pane.liveView === "waiting"
                    spacing: Style.gap
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Style.gap
                        InkSpinner {
                            visible: pane.terminalWorking
                            Layout.preferredWidth: Style.buttonHeight
                            running: visible && !Style.settings.reduceMotion
                        }
                        InkMark {
                            visible: pane.liveView === "waiting"
                            filled: true
                            tone: theme.attention
                            size: Math.round(Style.base * 0.9)
                        }
                        BodyText {
                            Layout.fillWidth: true
                            color: pane.liveView === "waiting" ? theme.attention : Style.text
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            text: pane.liveView === "waiting"
                                  ? (pane.request ? qsTr("Needs your OK: %1").arg(pane.request.words)
                                                  : qsTr("Needs your OK in its terminal"))
                                  : qsTr("Working in its terminal: %1").arg(pane.live.doing || qsTr("thinking…"))
                        }
                        QuietButton {
                            compact: true
                            visible: pane.terminalWorking && steering.installed
                            danger: true
                            text: qsTr("■ Stop")
                            ToolTip.visible: hovered
                            ToolTip.text: qsTr("Stop at its next step")
                            onClicked: pane.stopTerminal()
                        }
                        QuietButton {
                            compact: true
                            // The line below the box has its own when it shows.
                            visible: (pane.inTerminal || pane.liveView === "waiting") && !pane.answerInTerminal && !pane.noteCantLand
                            primary: pane.liveView === "waiting" && !pane.canAnswer
                            text: pane.liveView === "waiting" && !pane.canAnswer ? qsTr("Answer in terminal") : qsTr("Show terminal")
                            onClicked: pane.showTerminal()
                        }
                    }
                    // Exactly what it wants to run.
                    Text {
                        Layout.fillWidth: true
                        visible: pane.canAnswer && !!pane.request.detail
                        text: pane.request ? (pane.request.detail || "") : ""
                        color: Style.text
                        wrapMode: Text.WrapAnywhere
                        maximumLineCount: 4
                        elide: Text.ElideRight
                        font.family: Style.codeFont
                        font.pixelSize: Style.small
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        visible: pane.canAnswer
                        spacing: Style.gap
                        QuietButton {
                            primary: true
                            text: qsTr("✓ Allow")
                            onClicked: win.toast(steering.allow(transcript.sessionId) ? qsTr("Allowed") : qsTr("Too late. Answer it in its terminal."))
                        }
                        QuietButton {
                            danger: true
                            text: composer.text.trim() ? qsTr("✕ Deny and send what you wrote") : qsTr("✕ Deny")
                            onClicked: {
                                const ok = steering.deny(transcript.sessionId, composer.text.trim());
                                if (ok)
                                    composer.text = "";
                                win.toast(ok ? qsTr("Denied") : qsTr("Too late. Answer it in its terminal."));
                            }
                        }
                        Item { Layout.fillWidth: true }
                    }
                    // A note on its way, not picked up yet.
                    RowLayout {
                        Layout.fillWidth: true
                        visible: !!pane.note.action
                        spacing: Style.gap
                        BodyText {
                            Layout.fillWidth: true
                            color: theme.attention
                            font.pixelSize: Style.small
                            text: pane.note.action === "stop"
                                  ? qsTr("Stop is on its way. Claude gets it at its next step.")
                                  : qsTr("On its way: “%1”").arg(pane.note.message || "")
                        }
                        QuietButton {
                            compact: true
                            text: qsTr("Cancel")
                            onClicked: {
                                steering.cancel(transcript.sessionId);
                                pane.noteTick++;
                            }
                        }
                    }
                }

                // Open in a terminal and out of a note's reach: one plain
                // line says where to answer, with the way there (f). Without
                // the hook this replaces the box.
                RowLayout {
                    Layout.fillWidth: true
                    visible: pane.answerInTerminal || pane.noteCantLand
                    spacing: Style.gap
                    InkMark {
                        filled: false
                        tone: Style.text
                        size: Math.round(Style.base * 0.8)
                    }
                    BodyText {
                        Layout.fillWidth: true
                        color: Style.text
                        text: pane.answerInTerminal ? qsTr("This chat is open in a terminal. Answer there.")
                              : pane.liveView === "waiting" ? qsTr("This chat is open in a terminal, asking there. A note can't reach it now.")
                              : qsTr("This chat is open in a terminal, at its prompt. A note can't reach it now.")
                    }
                    QuietButton {
                        primary: true
                        text: qsTr("Show terminal")
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Bring its terminal forward (f)")
                        onClicked: pane.showTerminal()
                    }
                }
                QuietButton {
                    visible: pane.answerInTerminal
                    compact: true
                    text: qsTr("Turn on terminal chats (Aa → Terminal chats)")
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("Then you can tell it things from here while it works")
                    onClicked: settingsPopup.open()
                }

                // What Claude is doing right now.
                RowLayout {
                    Layout.fillWidth: true
                    visible: chat.running
                    spacing: Style.gap
                    id: workingRow
                    // How long this reply has been going, so a long wait
                    // reads as work and not as a hang.
                    property int seconds: 0
                    Timer {
                        interval: 1000
                        repeat: true
                        triggeredOnStart: true
                        running: chat.running
                        onTriggered: workingRow.seconds = Math.max(0, Math.round((Date.now() - chat.startedAt) / 1000))
                    }
                    InkSpinner {
                        Layout.preferredWidth: Style.buttonHeight
                        running: chat.running
                    }
                    DecodeText {
                        Layout.fillWidth: true
                        value: chat.status || qsTr("Working…")
                        color: Style.dim
                        font.family: Style.uiFont
                        font.pixelSize: Style.base
                        font.letterSpacing: Style.letterSpacing
                        lineHeight: Style.lineHeight
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                    }
                    Text {
                        visible: chat.running && workingRow.seconds >= 3
                        text: workingRow.seconds < 60
                              ? qsTr("%1s").arg(workingRow.seconds)
                              : qsTr("%1m %2s").arg(Math.floor(workingRow.seconds / 60)).arg(workingRow.seconds % 60)
                        color: Style.faint
                        font.family: Style.uiFont
                        font.pixelSize: Style.small
                        font.features: { "tnum": 1 }
                    }
                    QuietButton {
                        compact: true
                        // Never for a chat a terminal has open too: that
                        // would start another copy of it.
                        visible: composer.text.trim().length > 0 && !pane.inTerminal
                        text: qsTr("Tell it now")
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Stop this reply and send what you wrote right away")
                        onClicked: {
                            const text = composer.text.trim();
                            composer.text = "";
                            chat.steer(transcript.sessionId, win.folder, text);
                            win.toast(qsTr("Changing course"));
                        }
                    }
                    QuietButton {
                        compact: true
                        danger: true
                        text: qsTr("■ Stop")
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Stop this reply. Queued messages wait.")
                        onClicked: chat.stop()
                    }
                }

                // Messages written while Claude works wait here, oldest first.
                Repeater {
                    model: chat.queued
                    delegate: Rectangle {
                        id: queuedCard
                        required property string modelData
                        required property int index
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.buttonHeight
                        radius: Math.min(6, theme.radius)
                        color: Style.raised
                        border.color: Style.hairline

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 2
                            spacing: 6
                            Text {
                                text: qsTr("Queued:")
                                color: Style.dim
                                font.family: Style.uiFont
                                font.pixelSize: Style.small
                                font.weight: Font.Medium
                                font.letterSpacing: Style.letterSpacing
                            }
                            Text {
                                Layout.fillWidth: true
                                text: queuedCard.modelData.replace(/\s+/g, " ")
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                color: Style.text
                                font.family: Style.uiFont
                                font.pixelSize: Style.small
                                font.letterSpacing: Style.letterSpacing
                                HoverHandler { id: queuedHover }
                                ToolTip.visible: queuedHover.hovered
                                ToolTip.text: queuedCard.modelData
                                ToolTip.delay: 300
                            }
                            QuietButton {
                                Layout.preferredHeight: Style.buttonHeight - 4
                                Layout.preferredWidth: Style.buttonHeight - 4
                                compact: true
                                text: "×"
                                ToolTip.visible: hovered
                                ToolTip.text: qsTr("Remove from the queue")
                                onClicked: chat.removeQueued(queuedCard.index)
                            }
                        }
                    }
                }

                // After a stop or an error the queue waits for a go-ahead.
                RowLayout {
                    Layout.fillWidth: true
                    visible: !chat.running && chat.queued.length > 0
                    spacing: Style.gap
                    BodyText {
                        Layout.fillWidth: true
                        color: Style.dim
                        font.pixelSize: Style.small
                        text: qsTr("Claude stopped. Your queued messages are waiting.")
                    }
                    QuietButton {
                        compact: true
                        text: qsTr("Clear")
                        onClicked: chat.clearQueue()
                    }
                    QuietButton {
                        compact: true
                        primary: true
                        text: qsTr("Send now")
                        onClicked: chat.sendQueued()
                    }
                }

                // Back to the newest message, in the composer rather than
                // floating over the chat, so it never covers any text.
                QuietButton {
                    id: jumpPill
                    visible: !list.atBottom && list.count > 0
                    Layout.alignment: Qt.AlignHCenter
                    compact: true
                    text: "↓ " + qsTr("Jump to latest")
                    onClicked: list.toEnd()
                }

                // Quick replies once Claude has answered: one click each,
                // so common answers need no typing.
                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    visible: pane.hasChat && !transcript.isAgent && !chat.running && !pane.inTerminal && composer.length === 0
                             && pane.attachments.length === 0 && transcript.count > 0
                             && transcript.get(transcript.count - 1).kind === "assistant"
                    // Short labels keep them on one line; the full
                    // sentence is what Claude gets.
                    Repeater {
                        model: [
                            { label: qsTr("Go ahead"), text: qsTr("Yes, go ahead.") },
                            { label: qsTr("Simpler, please"), text: qsTr("Explain that again in simpler, shorter words.") },
                            { label: qsTr("What changed?"), text: qsTr("What did you change, and why?") },
                            { label: qsTr("Run tests"), text: qsTr("Run the tests and tell me the result.") }
                        ]
                        delegate: QuietButton {
                            required property var modelData
                            compact: true
                            text: modelData.label
                            ToolTip.visible: hovered
                            ToolTip.text: modelData.text
                            onClicked: pane.quickSend(modelData.text)
                        }
                    }
                }

                // Pictures and files going with the next message.
                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    visible: pane.attachments.length > 0 && !pane.answerInTerminal
                    Repeater {
                        model: pane.attachments
                        delegate: Rectangle {
                            id: chip
                            required property string modelData
                            required property int index
                            readonly property bool picture: launcher.isImage(modelData)
                            width: chipRow.implicitWidth + 12
                            height: Math.max(Style.buttonHeight, chipRow.implicitHeight + 8)
                            radius: Style.radiusSmall
                            color: Style.raised
                            border.width: 1
                            border.color: Style.hairline
                            Row {
                                id: chipRow
                                x: 6
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 6
                                Image {
                                    visible: chip.picture
                                    source: chip.picture ? "file://" + chip.modelData : ""
                                    width: visible ? Style.buttonHeight + 8 : 0
                                    height: Style.buttonHeight
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                Text {
                                    text: (chip.picture ? "" : "📄︎ ") + chip.modelData.split("/").pop()
                                    color: Style.text
                                    font.family: Style.uiFont
                                    font.pixelSize: Style.small
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                QuietButton {
                                    compact: true
                                    flat: true
                                    text: "×"
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Remove")
                                    anchors.verticalCenter: parent.verticalCenter
                                    onClicked: pane.detach(chip.index)
                                }
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    visible: !pane.answerInTerminal
                    spacing: Style.gap

                    ScrollView {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(composer.implicitHeight, Style.base * 10)

                        TextArea {
                            id: composer
                            objectName: "composer"
                            // Our own hint instead of Material's floating
                            // one, which sits wrong in a short box.
                            readonly property string hint: !hasChatOrFolder ? qsTr("Pick a chat first")
                                           : transcript.isAgent ? qsTr("Helpers can't take messages")
                                           : pane.terminalWorking ? qsTr("Tell it… (it gets this at its next step)")
                                           : pane.noteCantLand ? qsTr("Write here, then copy it")
                                           : pane.canAnswer ? qsTr("Why not, or what to do instead (then Deny)")
                                           : chat.running ? qsTr("Write the next message. It waits its turn.")
                                           : qsTr("Write a message to Claude")
                            Text {
                                x: composer.leftPadding
                                y: composer.topPadding
                                width: composer.width - composer.leftPadding - composer.rightPadding
                                visible: composer.length === 0 && composer.preeditText === ""
                                text: composer.hint
                                elide: Text.ElideRight
                                color: Style.faint
                                font: composer.font
                            }
                            readonly property bool hasChatOrFolder: pane.hasChat || win.folder !== ""
                            enabled: hasChatOrFolder && !transcript.isAgent
                            wrapMode: TextEdit.Wrap
                            topPadding: 10
                            bottomPadding: 10
                            // Material's own minimum is tall; one line plus air is enough.
                            implicitHeight: Math.max(contentHeight + topPadding + bottomPadding, Style.rowHeight + 6)
                            font.family: Style.uiFont
                            font.pixelSize: Style.base
                            font.letterSpacing: Style.letterSpacing
                            // Our own frame: Material's outline is drawn lower
                            // than the box, which pushed the text against the
                            // top edge.
                            // No box: the words sit on one ruled line, which
                            // takes the accent while you write.
                            background: Item {
                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    height: 1
                                    color: composer.activeFocus ? theme.accent : Style.line
                                }
                            }
                            leftPadding: 12
                            rightPadding: 12
                            // Material keeps room above for a floating label
                            // we don't use; without it the frame and the text
                            // line up.
                            topInset: 0
                            bottomInset: 0
                            onTextChanged: {
                                const d = pane.drafts;
                                d[pane.draftKey] = text;
                                if (!pane.settingText) {
                                    pane.historyAt = -1;
                                    pane.suggestHidden = false;
                                }
                                pane.updateSuggestions();
                            }
                            onCursorPositionChanged: if (!pane.settingText) pane.updateSuggestions()
                            onActiveFocusChanged: if (!activeFocus) pane.suggestHidden = false
                            // Esc belongs to the box while it has something to
                            // do here (close suggestions, stop Claude), before
                            // the window's own Esc shortcut sees it.
                            Keys.onShortcutOverride: event => {
                                if (event.key === Qt.Key_Escape && (pane.suggesting || chat.running))
                                    event.accepted = true;
                            }
                            Keys.onPressed: event => {
                                const k = event.key;
                                const shift = event.modifiers & Qt.ShiftModifier;
                                if (pane.suggesting) {
                                    if (k === Qt.Key_Down || k === Qt.Key_Up) {
                                        const n = pane.suggestions.length;
                                        pane.suggestAt = (pane.suggestAt + (k === Qt.Key_Down ? 1 : n - 1)) % n;
                                        event.accepted = true;
                                        return;
                                    }
                                    if (k === Qt.Key_Tab || ((k === Qt.Key_Return || k === Qt.Key_Enter) && !shift)) {
                                        pane.acceptSuggestion(pane.suggestAt);
                                        event.accepted = true;
                                        return;
                                    }
                                    if (k === Qt.Key_Escape) {
                                        pane.suggestHidden = true;
                                        event.accepted = true;
                                        return;
                                    }
                                }
                                // A picture on the clipboard becomes an
                                // attachment; plain text pastes as usual.
                                if (k === Qt.Key_V && (event.modifiers & Qt.ControlModifier)
                                        && launcher.clipboardHasImage() && pane.pasteImage()) {
                                    event.accepted = true;
                                    return;
                                }
                                if (k === Qt.Key_Escape && chat.running) {
                                    chat.stop();
                                    win.toast(qsTr("Stopped"));
                                    event.accepted = true;
                                    return;
                                }
                                // Earlier messages, like the CLI: Up on the first
                                // line, Down on the last.
                                if (k === Qt.Key_Up && !shift
                                        && text.lastIndexOf("\n", cursorPosition - 1) === -1
                                        && pane.browse(-1)) {
                                    event.accepted = true;
                                    return;
                                }
                                if (k === Qt.Key_Down && !shift
                                        && text.indexOf("\n", cursorPosition) === -1
                                        && pane.browse(1)) {
                                    event.accepted = true;
                                    return;
                                }
                                if ((k === Qt.Key_Return || k === Qt.Key_Enter) && !shift) {
                                    pane.send();
                                    event.accepted = true;
                                }
                            }

                            // Drop pictures or files on the box to send them along.
                            DropArea {
                                anchors.fill: parent
                                keys: ["text/uri-list"]
                                onDropped: drop => {
                                    for (const url of drop.urls) {
                                        const s = url.toString();
                                        if (s.startsWith("file://"))
                                            pane.attach(decodeURIComponent(s.slice(7)));
                                    }
                                    drop.acceptProposedAction();
                                }
                            }

                            // Suggestions for "/" commands and "@" files, above
                            // the box. Keys stay in the box: Up/Down pick,
                            // Tab or Enter takes one, Esc hides them.
                            Popup {
                                id: suggestPopup
                                parent: composer
                                x: 0
                                y: -height - 6
                                width: Math.min(Math.max(composer.width, Style.base * 30), Style.base * 46)
                                padding: 4
                                visible: pane.suggesting
                                focus: false
                                closePolicy: Popup.NoAutoClose
                                background: Rectangle {
                                    color: Style.raised
                                    radius: Style.radius
                                    border.width: 1
                                    border.color: Style.hairline
                                }
                                contentItem: ListView {
                                    // Tall lists scroll; the picked row stays in view.
                                    implicitHeight: Math.min(contentHeight, Style.base * 26)
                                    interactive: contentHeight > height
                                    clip: true
                                    onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
                                    model: pane.suggestions
                                    currentIndex: pane.suggestAt
                                    delegate: Rectangle {
                                        required property var modelData
                                        required property int index
                                        width: ListView.view.width
                                        height: Style.rowHeight
                                        radius: Style.radiusSmall
                                        color: index === pane.suggestAt ? Style.selected
                                             : suggestMouse.containsMouse ? Style.hover : "transparent"
                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: Style.gap
                                            anchors.rightMargin: Style.gap
                                            spacing: Style.gap
                                            Text {
                                                text: modelData.label
                                                color: Style.text
                                                font.family: modelData.kind === "file" ? Style.codeFont : Style.uiFont
                                                font.pixelSize: modelData.kind === "file" ? Style.code : Style.base
                                                font.weight: Font.Medium
                                                // Files keep their name, commands their start.
                                                elide: modelData.kind === "file" ? Text.ElideLeft : Text.ElideRight
                                                Layout.maximumWidth: parent.width * (modelData.hint ? 0.5 : 1)
                                            }
                                            // Whose it is: "yours", "this project",
                                            // a plugin's name. Words, not colour.
                                            Rectangle {
                                                visible: !!modelData.tag
                                                Layout.preferredWidth: tagText.implicitWidth + 12
                                                Layout.preferredHeight: tagText.implicitHeight + 4
                                                radius: Style.radiusSmall
                                                color: modelData.own ? Style.skillBg : "transparent"
                                                border.width: 1
                                                border.color: modelData.own ? Style.tint(Style.skillTone, 0.6) : Style.line
                                                Text {
                                                    id: tagText
                                                    anchors.centerIn: parent
                                                    text: modelData.tag || ""
                                                    color: modelData.own ? Style.skillTone : Style.dim
                                                    font.family: Style.uiFont
                                                    font.pixelSize: Math.max(11, Style.small - 1)
                                                }
                                            }
                                            Text {
                                                visible: modelData.hint !== ""
                                                text: modelData.hint
                                                color: Style.dim
                                                font.family: Style.uiFont
                                                font.pixelSize: Style.small
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                        }
                                        MouseArea {
                                            id: suggestMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            onClicked: pane.acceptSuggestion(index)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Talk instead of typing, through Superwhisper, which
                    // types the words into the box. Ctrl+M does the same.
                    QuietButton {
                        Layout.alignment: Qt.AlignBottom
                        Layout.bottomMargin: 2
                        visible: voice.available && !transcript.isAgent
                        text: voice.listening ? qsTr("■ Stop talking")
                            : voice.phase === "processing" ? qsTr("Writing…") : qsTr("● Talk")
                        labelColor: voice.listening ? Style.warnText : hovered ? Style.text : Style.dim
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Talk instead of typing (Ctrl+M)")
                        onClicked: pane.talk()
                    }

                    QuietButton {
                        Layout.alignment: Qt.AlignBottom
                        Layout.bottomMargin: 2
                        primary: true
                        text: pane.noteCantLand ? qsTr("Copy and show terminal") : qsTr("Send")
                        enabled: (composer.text.trim() !== "" || pane.attachments.length > 0) && composer.enabled
                        ToolTip.visible: hovered && chat.running
                        ToolTip.text: qsTr("Claude is busy, so this waits its turn.")
                        onClicked: pane.send()
                    }
                }

                // Quiet options under the box. They wrap onto a second line
                // when the pane is narrow rather than running off the edge.
                Flow {
                    Layout.fillWidth: true
                    visible: !pane.answerInTerminal
                    spacing: Style.gap

                    // The mode as a word with a ▾. Bypass is in the
                    // warning colour, with a warning sign.
                    QuietButton {
                        id: modePill
                        readonly property bool risky: chat.permissionMode === "bypassPermissions"
                        compact: true
                        text: pane.modeLabel(chat.permissionMode) + "  ▾"
                        labelColor: risky ? Style.warnText : hovered ? Style.text : Style.dim
                        ToolTip.visible: hovered
                        ToolTip.text: pane.modeInfo(chat.permissionMode).tip + "\n" + qsTr("Shift+Tab changes the mode.")
                        onClicked: modeMenu.open()

                        Menu {
                            id: modeMenu
                            y: -height
                            Material.roundedScale: theme.radius
                            Repeater {
                                model: pane.modes
                                delegate: MenuItem {
                                    required property var modelData
                                    text: pane.modeLabel(modelData.value)
                                    checkable: true
                                    checked: modelData.value === chat.permissionMode
                                    font.family: Style.uiFont
                                    font.pixelSize: Style.base
                                    Material.foreground: modelData.value === "bypassPermissions" ? Style.warnText : Style.text
                                    onTriggered: pane.setMode(modelData.value)
                                }
                            }
                        }
                    }

                    OptionPicker {
                        id: modelPicker
                        label: qsTr("Model")
                        options: [
                            { value: "", text: qsTr("Default") },
                            { value: "sonnet", text: "Sonnet" },
                            { value: "opus", text: "Opus" },
                            { value: "haiku", text: "Haiku" }
                        ]
                        value: chat.model
                        onPicked: v => chat.model = v
                    }
                    OptionPicker {
                        id: effortPicker
                        label: qsTr("Effort")
                        options: [
                            { value: "", text: qsTr("Default") },
                            { value: "low", text: qsTr("Low") },
                            { value: "medium", text: qsTr("Medium") },
                            { value: "high", text: qsTr("High") },
                            { value: "xhigh", text: qsTr("Extra high") },
                            { value: "max", text: qsTr("Max") }
                        ]
                        value: chat.effort
                        tip: qsTr("How hard Claude thinks before it answers. Higher is slower and uses more tokens.")
                        onPicked: v => chat.effort = v
                    }

                    // Asks Claude for short sentences and everyday words.
                    QuietButton {
                        compact: true
                        text: chat.plainWords ? qsTr("✓ Plain words") : qsTr("Plain words")
                        labelColor: chat.plainWords ? Style.text : hovered ? Style.text : Style.dim
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Ask Claude to answer in short sentences and simple words.")
                        onClicked: chat.plainWords = !chat.plainWords
                    }

                    // Adds the picture on the clipboard, for anyone who
                    // doesn't know Ctrl+V does it.
                    QuietButton {
                        compact: true
                        text: qsTr("📎︎ Picture")
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Add the picture you copied (Ctrl+V), or drop a file on the box")
                        onClicked: {
                            if (!pane.pasteImage())
                                win.toast(qsTr("Copy a picture first, then press this (or drop a file on the box)."));
                        }
                    }

                    Text {
                        visible: !chat.claudePath
                        wrapMode: Text.Wrap
                        text: qsTr("Claude Code is not installed")
                        color: Style.warnText
                        font.family: Style.uiFont
                        font.pixelSize: Style.small
                    }
                }
            }
        }
    }

    // Bypass runs anything, so it always asks first.
    Dialog {
        id: bypassDialog
        objectName: "bypassDialog"
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(parent.width - 48, Style.base * 30)
        modal: true
        padding: Style.pad + 6
        Material.theme: Material.Dark
        Material.roundedScale: theme.radius
        Overlay.modal: Rectangle { color: "#b0080a0c" }
        focus: true
        closePolicy: Popup.CloseOnEscape
        onOpened: cancelButton.forceActiveFocus()

        background: Rectangle {
            color: Style.panel
            radius: theme.radius
            border.color: Style.warnText
        }

        contentItem: ColumnLayout {
            spacing: Style.gap + 4
            // The window's own Esc shortcut would win over the dialog, so
            // the dialog claims Esc first and treats it as Cancel.
            Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Escape || event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab
            Keys.onEscapePressed: bypassDialog.close()
            Text {
                Layout.fillWidth: true
                text: "⚠\uFE0E " + qsTr("Use Bypass mode?")
                color: Style.warnText
                wrapMode: Text.Wrap
                font.family: Style.uiFont
                font.pixelSize: Style.title
                font.weight: Font.Medium
                font.letterSpacing: Style.letterSpacing
            }
            BodyText {
                Layout.fillWidth: true
                text: qsTr("Claude will run any command without asking. Only use this in folders you trust.")
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 4
                spacing: Style.gap
                Item { Layout.fillWidth: true }
                QuietButton {
                    id: cancelButton
                    text: qsTr("Cancel")
                    onClicked: bypassDialog.close()
                }
                QuietButton {
                    text: qsTr("Use Bypass")
                    labelColor: Style.window
                    tone: Style.warnText
                    onClicked: {
                        chat.permissionMode = "bypassPermissions";
                        bypassDialog.close();
                    }
                }
            }
        }
    }
}
