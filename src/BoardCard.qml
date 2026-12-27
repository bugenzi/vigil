import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// One chat on the board, readable from across the room: the project, the
// chat's name, its state as a large word with a shape, what it is doing
// now, and its last steps. Below that, only what helps you decide what to
// do next: tell it something, stop it, or find its terminal.
//
// Keyboard first. With the card focused: Enter opens the whole chat,
// t writes to Claude, s stops it, f brings its terminal forward; arrows or
// j/k move between cards (the board does the moving). The keys show on
// the focused card.
FocusScope {
    id: card
    // The chat's map from sessions.sessions, plus `view` (Style.chatState).
    property var item: ({})
    // Bumped by the board so notes waiting for a terminal chat re-read.
    property int tick: 0
    signal open()
    signal askSteering()
    signal move(int step)
    signal moveRow(int step)

    readonly property string view: item.view || "idle"
    readonly property bool needsYou: Style.needsYou(view)
    readonly property bool working: view === "working"
    // Vigil runs this chat itself, so it can stop it directly.
    readonly property bool ownedHere: (chat.runningIds || []).indexOf(item.id) >= 0
    // Open in a terminal: a claude process Vigil didn't start has it. Vigil
    // never starts a second copy of such a chat (issue #14).
    readonly property bool terminal: !!item.inTerminal
    // Steering a chat Vigil doesn't run goes through the opt-in hook. The
    // controls show on every working card either way; without the hook,
    // using one asks to turn it on first.
    readonly property bool canSteer: working && (ownedHere || steering.installed)
    readonly property bool canReply: view === "yourturn" && !terminal
    // Your turn, or working without the hook: nothing from here can reach
    // it. One line says to answer in the terminal instead of a box.
    readonly property bool answerInTerminal: terminal && (view === "yourturn" || (working && !steering.installed))
    readonly property bool canTell: (working && !answerInTerminal) || canReply
    readonly property bool canStop: working
    readonly property bool canFocusTerminal: !ownedHere && (terminal || view === "waiting")
    // Claude asks through Vigil's hook: you can allow or deny it right here.
    readonly property var request: item.request || null
    readonly property bool canAnswer: view === "waiting" && !!request
    // Seconds left before the terminal asks instead.
    property int secondsLeft: 0
    readonly property var note: (tick, terminal ? steering.pending(item.id) : ({}))
    readonly property bool calm: Style.settings.reduceMotion
    readonly property bool big: needsYou || working
    readonly property bool lit: activeFocus
    readonly property color stateTone: needsYou ? theme.attention : working ? Style.dim : Style.faint

    implicitHeight: frame.implicitHeight
    activeFocusOnTab: true

    // Leaves the box and comes back to the card (Esc, from the window).
    function leaveBox() {
        if (!tellBox.activeFocus && !denyBox.activeFocus)
            return false;
        card.forceActiveFocus();
        return true;
    }

    // ---- What the keys and buttons do ------------------------------------

    function stop() {
        if (!canStop)
            return;
        if (!canSteer) {
            card.askSteering();
            return;
        }
        if (ownedHere) {
            chat.stopSession(item.id);
        } else {
            steering.stop(item.id);
            tick++;
            win.toast(qsTr("Claude stops at its next step"));
        }
    }
    function allow() {
        if (!canAnswer)
            return;
        if (steering.allow(item.id))
            win.toast(qsTr("Allowed"));
        else
            win.toast(qsTr("Too late. Answer it in its terminal."));
    }
    function deny(words) {
        if (!canAnswer)
            return;
        if (steering.deny(item.id, (words || "").trim()))
            win.toast(qsTr("Denied"));
        else
            win.toast(qsTr("Too late. Answer it in its terminal."));
        denyBox.text = "";
        card.forceActiveFocus();
    }
    function tell() {
        if (canAnswer) {
            denyBox.forceActiveFocus();
            return;
        }
        if (answerInTerminal) {
            win.toast(qsTr("This chat is open in a terminal. Answer there."));
            return;
        }
        if (working && !canSteer)
            card.askSteering();
        else if (canTell)
            tellBox.forceActiveFocus();
    }
    function showTerminal() {
        if (!canFocusTerminal)
            return;
        if (!launcher.focusTerminal(item.pid || 0))
            win.toast(qsTr("Couldn't find its window. In tmux, switch to it there."));
    }
    function send(text) {
        text = text.trim();
        if (!text)
            return;
        if (answerInTerminal) {
            win.toast(qsTr("This chat is open in a terminal. Answer there."));
            return;
        }
        if (canReply) {
            sessions.markSeen(item.id);
            chat.send(item.id, item.cwd, text);
            win.toast(qsTr("Sent"));
        } else if (ownedHere) {
            chat.steer(item.id, item.cwd, text);
            win.toast(qsTr("Changing course"));
        } else if (canSteer) {
            steering.steer(item.id, text);
            tick++;
            win.toast(qsTr("Claude gets it at its next step"));
        }
        else {
            card.askSteering();
            return;
        }
        tellBox.text = "";
        card.forceActiveFocus();
    }

    Keys.onPressed: event => {
        if (tellBox.activeFocus || denyBox.activeFocus)
            return;
        switch (event.key) {
        case Qt.Key_A: if (!card.canAnswer) return; card.allow(); break;
        case Qt.Key_D: if (!card.canAnswer) return; card.deny(""); break;
        case Qt.Key_Return:
        case Qt.Key_Enter: card.open(); break;
        case Qt.Key_J:
        case Qt.Key_Right: card.move(1); break;
        case Qt.Key_K:
        case Qt.Key_Left: card.move(-1); break;
        case Qt.Key_Down: card.moveRow(1); break;
        case Qt.Key_Up: card.moveRow(-1); break;
        case Qt.Key_S: card.stop(); break;
        case Qt.Key_T: card.tell(); break;
        case Qt.Key_F: card.showTerminal(); break;
        default: return;
        }
        event.accepted = true;
    }

    Rectangle {
        id: frame
        anchors.left: parent.left
        anchors.right: parent.right
        implicitHeight: body.implicitHeight + 2 * Style.pad
        radius: Style.radius
        color: card.activeFocus ? Style.selected
               : card.needsYou ? Qt.tint(Style.panel, Style.tint(theme.attention, 0.07))
               : hover.hovered ? Style.hover : Style.panel
        border.width: card.activeFocus ? 2 : 1
        border.color: card.activeFocus ? theme.accent
                      : card.needsYou ? Style.tint(theme.attention, 0.5) : Style.line

        HoverHandler { id: hover }
        // Behind everything, so the buttons and the box get their clicks.
        MouseArea {
            anchors.fill: parent
            z: -1
            cursorShape: Qt.PointingHandCursor
            onClicked: card.open()
        }

        // A strip down the left edge in the state's colour.
        Rectangle {
            width: card.needsYou ? 6 : 4
            radius: 2
            height: parent.height - 2 * Style.radius
            anchors.verticalCenter: parent.verticalCenter
            color: card.needsYou ? theme.attention : card.working ? Style.text : Style.line
        }

        ColumnLayout {
            id: body
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Style.pad
            anchors.leftMargin: Style.pad + 8
            spacing: Style.gap

            // The project, with the same monogram badge as in the chat list.
            RowLayout {
                Layout.fillWidth: true
                spacing: Style.gap
                ProjectBadge {
                    size: Math.round(Style.base * 1.6)
                    monogram: chatList.monogram(card.item.project || "")
                    hue: chatList.hue(chatList.groupKey(card.item.cwd || "", card.item.project || ""))
                }
                Text {
                    Layout.fillWidth: true
                    text: (card.item.project || "") + "  ·  " + Style.timeAgo(card.item.updatedMs)
                    color: Style.dim
                    elide: Text.ElideRight
                    font.family: Style.uiFont
                    font.pixelSize: Style.small
                    font.letterSpacing: Style.letterSpacing + 0.4
                }
            }

            Text {
                Layout.fillWidth: true
                text: card.item.title || ""
                color: Style.text
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                lineHeight: 1.2
                font.family: Style.uiFont
                font.pixelSize: Style.title
                font.weight: Font.DemiBold
                font.letterSpacing: Style.letterSpacing
            }

            // The state, large: a shape and a word.
            RowLayout {
                spacing: Style.gap
                InkMark {
                    visible: card.needsYou
                    filled: true
                    tone: theme.attention
                    size: Math.round(Style.base * 0.9)
                }
                InkSpinner {
                    visible: card.working
                    running: visible && !card.calm
                    size: Math.round(Style.base * 1.2)
                    color: Style.text
                }
                Text {
                    visible: card.view === "done"
                    text: "✓"
                    color: Style.dim
                    font.pixelSize: Math.round(Style.base * 1.3)
                }
                Text {
                    visible: card.view === "idle"
                    text: "■"
                    color: Style.faint
                    font.pixelSize: Style.small
                }
                Text {
                    text: card.view === "idle" ? qsTr("Stopped") : Style.chatStateWord(card.view)
                    color: card.stateTone
                    font.family: Style.uiFont
                    // Needs you is the loudest thing on the board; working
                    // is clear but a step quieter.
                    font.pixelSize: card.needsYou ? Math.round(Style.base * 2) : card.working ? Math.round(Style.base * 1.45) : Style.title
                    font.weight: card.needsYou ? Font.Bold : Font.Normal
                    font.letterSpacing: Style.letterSpacing
                }
            }

            // What it does now, wants, or last said.
            BodyText {
                Layout.fillWidth: true
                visible: text !== ""
                maximumLineCount: card.needsYou ? 5 : 2
                elide: Text.ElideRight
                color: card.view === "waiting" ? theme.attention : card.working ? Style.text : Style.dim
                text: card.view === "waiting"
                      ? (card.item.doing ? qsTr("Wants to: %1").arg(card.item.doing) : qsTr("Wants your OK to go on."))
                      : card.working ? (card.item.doing || qsTr("Thinking…"))
                      : (card.item.said || card.item.asked || "")
            }
            // Under a waiting request, why: what Claude said before it.
            BodyText {
                Layout.fillWidth: true
                visible: card.view === "waiting" && !!card.item.said
                text: card.item.said || ""
                color: Style.dim
                font.pixelSize: Style.small
                maximumLineCount: 3
                elide: Text.ElideRight
            }

            // A finished turn: which files changed and whether tests passed.
            // A file opens the chat at that file's changes.
            WhatChanged {
                Layout.fillWidth: true
                visible: (card.view === "done" || card.view === "yourturn") && !!(card.item.changes && card.item.changes.words)
                changes: card.item.changes || ({})
                maxFiles: card.view === "yourturn" ? 4 : 2
                onFileClicked: path => {
                    card.open();
                    Qt.callLater(win.showFile, path);
                }
            }

            // Pictures from its latest turn (its screenshots), up to three.
            ImageStrip {
                Layout.fillWidth: true
                paths: card.item.images || []
                thumbHeight: Math.round(Style.base * 7)
                thumbMaxWidth: Math.round(Style.base * 9)
                showNames: false
                onOpened: path => win.showImage(path, card.item.images)
            }

            // The last steps, newest on top. A new one fades in, so you can
            // see it is moving.
            ListView {
                id: steps
                Layout.fillWidth: true
                Layout.preferredHeight: contentHeight
                visible: card.working && count > 0
                interactive: false
                spacing: 2
                model: ListModel { id: stepModel }
                // Each step: its kind's shape in the kind's colour, then
                // its words.
                delegate: Row {
                    required property string words
                    required property string kind
                    required property int index
                    width: ListView.view.width
                    spacing: 8
                    Text {
                        id: stepGlyph
                        width: Math.round(Style.small * 1.1)
                        horizontalAlignment: Text.AlignHCenter
                        text: ink.glyphFor(kind)
                        color: Style.kindTone(kind)
                        opacity: index === 0 ? 1 : 0.75
                        font.family: Style.codeFont
                        font.pixelSize: Style.small
                    }
                    Text {
                        width: parent.width - stepGlyph.width - parent.spacing
                        text: words
                        elide: Text.ElideRight
                        color: index === 0 ? Style.dim : Style.faint
                        font.family: Style.uiFont
                        font.pixelSize: Style.small
                        font.letterSpacing: Style.letterSpacing
                    }
                }
                add: Transition {
                    enabled: !card.calm
                    NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 300 }
                }
            }

            // Asked through Vigil's hook: what exactly it wants to run.
            Rectangle {
                Layout.fillWidth: true
                visible: card.canAnswer && !!(card.request && card.request.detail)
                implicitHeight: detailText.implicitHeight + 2 * Style.gap
                radius: Style.radius
                color: Style.hover
                border.width: 1
                border.color: Style.line
                Text {
                    id: detailText
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Style.gap
                    text: card.request ? (card.request.detail || "") : ""
                    color: Style.text
                    wrapMode: Text.WrapAnywhere
                    maximumLineCount: 6
                    elide: Text.ElideRight
                    font.family: Style.codeFont
                    font.pixelSize: Style.small
                }
            }

            // Without the hook, Claude Code asks in its own terminal, and only
            // there can it be answered.
            BodyText {
                Layout.fillWidth: true
                visible: card.view === "waiting"
                color: Style.text
                font.pixelSize: Style.small
                text: card.canAnswer
                      ? qsTr("Answer here within %n seconds, or it asks in its terminal.", "", card.secondsLeft)
                      : qsTr("Claude is asking in its terminal. Press f to go there and allow or deny it.")
            }

            // Deny and tell it why, or what to do instead.
            RowLayout {
                Layout.fillWidth: true
                visible: card.canAnswer
                spacing: Style.gap
                TextField {
                    id: denyBox
                    Layout.fillWidth: true
                    placeholderText: qsTr("Deny and tell it… (what to do instead)")
                    font.family: Style.uiFont
                    font.pixelSize: Style.base
                    topPadding: 6
                    bottomPadding: 6
                    implicitHeight: Style.rowHeight
                    background: Item {
                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: 1
                            color: denyBox.activeFocus ? theme.accent : Style.line
                        }
                    }
                    Keys.onReturnPressed: card.deny(text)
                    Keys.onEnterPressed: card.deny(text)
                }
                QuietButton {
                    visible: denyBox.text.length > 0
                    text: qsTr("Deny and send")
                    onClicked: card.deny(denyBox.text)
                }
            }

            // A note left for a terminal chat, not picked up yet.
            RowLayout {
                Layout.fillWidth: true
                visible: card.terminal && !!card.note.action
                spacing: Style.gap
                BodyText {
                    Layout.fillWidth: true
                    color: theme.attention
                    font.pixelSize: Style.small
                    text: card.note.action === "stop"
                          ? qsTr("Stop is on its way. Claude gets it at its next step.")
                          : qsTr("On its way: “%1”").arg(card.note.message || "")
                }
                QuietButton {
                    compact: true
                    text: qsTr("Cancel")
                    onClicked: {
                        steering.cancel(card.item.id);
                        card.tick++;
                    }
                }
            }

            // Open in a terminal and out of reach from here: say where to
            // answer, in place of the box. Show terminal (f) is below.
            RowLayout {
                Layout.fillWidth: true
                visible: card.answerInTerminal
                spacing: Style.gap
                InkMark {
                    filled: false
                    tone: Style.text
                    size: Math.round(Style.base * 0.7)
                }
                BodyText {
                    Layout.fillWidth: true
                    color: Style.text
                    font.pixelSize: Style.small
                    text: !steering.installed ? qsTr("This chat is open in a terminal. Answer there.")
                                              : qsTr("Open in a terminal, at its prompt. Answer there.")
                }
            }

            // Tell it: answer a finished chat, or change a working one's
            // course. One box, the same key (t) for both.
            RowLayout {
                Layout.fillWidth: true
                visible: card.canTell
                spacing: Style.gap
                TextField {
                    id: tellBox
                    Layout.fillWidth: true
                    placeholderText: card.canReply ? qsTr("Tell it… (answer Claude)") : qsTr("Tell it… (change course)")
                    // Without the hook, a chat outside Vigil can't hear it yet.
                    onActiveFocusChanged: if (activeFocus && card.working && !card.canSteer) {
                        card.forceActiveFocus();
                        card.askSteering();
                    }
                    font.family: Style.uiFont
                    font.pixelSize: Style.base
                    topPadding: 6
                    bottomPadding: 6
                    implicitHeight: Style.rowHeight
                    background: Item {
                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: 1
                            color: tellBox.activeFocus ? theme.accent : Style.line
                        }
                    }
                    Keys.onReturnPressed: card.send(text)
                    Keys.onEnterPressed: card.send(text)
                }
                QuietButton {
                    visible: tellBox.text.length > 0
                    primary: true
                    text: qsTr("Send")
                    onClicked: card.send(tellBox.text)
                }
                QuietButton {
                    visible: card.canReply && tellBox.text.length === 0
                    text: qsTr("Go ahead")
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("Send “Yes, go ahead.”")
                    onClicked: card.send(qsTr("Yes, go ahead."))
                }
            }

            // The buttons, each with its key.
            Flow {
                Layout.fillWidth: true
                spacing: Style.gap
                visible: card.canStop || card.canFocusTerminal || card.canReply
                QuietButton {
                    visible: card.canAnswer
                    primary: true
                    text: qsTr("✓ Allow")
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("Let it run this once (a)")
                    onClicked: card.allow()
                }
                QuietButton {
                    visible: card.canAnswer
                    danger: true
                    text: qsTr("✕ Deny")
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("Say no (d)")
                    onClicked: card.deny("")
                }
                QuietButton {
                    visible: card.canStop
                    danger: true
                    text: qsTr("■ Stop")
                    ToolTip.visible: hovered
                    ToolTip.text: card.ownedHere ? qsTr("Stop now (s)") : qsTr("Stop at its next step (s)")
                    onClicked: card.stop()
                }
                QuietButton {
                    visible: card.canFocusTerminal
                    primary: (card.view === "waiting" && !card.canAnswer) || card.answerInTerminal
                    text: card.view === "waiting" || card.answerInTerminal ? qsTr("Answer in terminal") : qsTr("Show terminal")
                    ToolTip.visible: hovered
                    ToolTip.text: card.view === "waiting" ? qsTr("Answer it there (f)") : qsTr("Bring its terminal forward (f)")
                    onClicked: card.showTerminal()
                }
                QuietButton {
                    visible: card.answerInTerminal && !steering.installed
                    compact: true
                    text: qsTr("Turn on terminal chats (Aa → Terminal chats)")
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("Then you can tell it things from here while it works")
                    onClicked: settingsPopup.open()
                }
                QuietButton {
                    visible: card.view === "yourturn"
                    compact: true
                    text: qsTr("Mark read")
                    onClicked: sessions.markSeen(card.item.id)
                }
            }

            // The keys for this card, shown only while it has focus.
            Text {
                Layout.fillWidth: true
                visible: card.activeFocus
                wrapMode: Text.Wrap
                color: Style.dim
                font.family: Style.uiFont
                font.pixelSize: Style.small
                font.letterSpacing: Style.letterSpacing
                text: {
                    if (tellBox.activeFocus)
                        return qsTr("Enter send  ·  Esc back");
                    if (denyBox.activeFocus)
                        return qsTr("Enter deny and send  ·  Esc back");
                    const keys = [qsTr("Enter open")];
                    if (card.canAnswer)
                        keys.push(qsTr("a allow"), qsTr("d deny"), qsTr("t deny and tell it"));
                    if (card.canTell && !card.canAnswer)
                        keys.push(qsTr("t tell it"));
                    if (card.canStop)
                        keys.push(qsTr("s stop"));
                    if (card.canFocusTerminal)
                        keys.push(qsTr("f terminal"));
                    keys.push(qsTr("j k move"));
                    return keys.join("  ·  ");
                }
            }
        }
    }

    // New steps for the strip: only ones not shown yet come in, newest on
    // top, three at most. The first fill doesn't animate.
    function syncSteps() {
        const tools = card.item.recentTools || [];
        const recent = (card.item.recent || []).map((e, i) => {
            const tab = e.indexOf("\t");
            return { key: e.slice(0, tab), words: e.slice(tab + 1), kind: ink.kindOf(tools[i] || "") };
        });
        if (!card.working || recent.length === 0) {
            stepModel.clear();
            return;
        }
        if (stepModel.count === 0) {
            for (const r of recent.slice(-3).reverse())
                stepModel.append(r);
            return;
        }
        const newest = stepModel.get(0).key;
        const at = recent.findIndex(r => r.key === newest);
        if (at < 0) {
            stepModel.clear();
            for (const r of recent.slice(-3).reverse())
                stepModel.append(r);
            return;
        }
        for (const r of recent.slice(at + 1))
            stepModel.insert(0, r);
        while (stepModel.count > 3)
            stepModel.remove(stepModel.count - 1);
    }
    onItemChanged: syncSteps()

    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: card.canAnswer
        onTriggered: card.secondsLeft = Math.max(0, Math.round(((card.request ? card.request.until : 0) - Date.now()) / 1000))
    }
    Component.onCompleted: syncSteps()
}
