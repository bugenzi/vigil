import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// The board: every Claude Code chat on the machine as a card, across all
// projects. Chats that need you float to the top, then the ones working,
// then what finished or stopped today. It is the start page; clicking a
// card opens the whole chat, with its work log and git.
Rectangle {
    id: board
    color: Style.window

    signal openRequested(string file, string cwd)
    signal newChatRequested(string cwd)

    // Several chats at once in one project (see FleetDialog).
    function openFleet(cwd) {
        fleetDialog.start(cwd);
    }
    FleetDialog {
        id: fleetDialog
        projects: board.projects
    }

    property var needs: []
    property var working: []
    property var today: []
    property var projects: []
    property int tick: 0

    // Cards stay put while their chat changes, so a box you're typing in,
    // focus, and the sliding steps survive each refresh. A card only comes
    // and goes when its chat moves to another group.
    ListModel { id: needsModel }
    ListModel { id: workingModel }
    ListModel { id: todayModel }
    function syncModel(model, items) {
        const ids = items.map(i => i.id);
        for (let i = model.count - 1; i >= 0; --i)
            if (ids.indexOf(model.get(i).id) < 0)
                model.remove(i);
        for (let i = 0; i < items.length; ++i) {
            const json = JSON.stringify(items[i]);
            let at = -1;
            for (let k = i; k < model.count; ++k)
                if (model.get(k).id === items[i].id) {
                    at = k;
                    break;
                }
            if (at < 0) {
                model.insert(i, { id: items[i].id, json: json });
                continue;
            }
            if (at !== i)
                model.move(at, i, 1);
            if (model.get(i).json !== json)
                model.setProperty(i, "json", json);
        }
    }

    function rebuild() {
        const n = [], w = [], t = [], seen = {}, p = [];
        const dayAgo = Date.now() - 24 * 3600 * 1000;
        for (const s of sessions.sessions) {
            const view = Style.chatState(s);
            const item = Object.assign({ view: view, request: (steering.requests || {})[s.id] || null }, s);
            if (Style.needsYou(view))
                n.push(item);
            else if (view === "working")
                w.push(item);
            else if (s.updatedMs > dayAgo && (s.said || s.asked))
                t.push(item);
            if (s.cwd && !seen[s.cwd] && p.length < 6) {
                seen[s.cwd] = true;
                p.push({ cwd: s.cwd, project: s.project });
            }
        }
        // Waiting for your OK comes first: it holds Claude up.
        n.sort((a, b) => (a.view === "waiting" ? 0 : 1) - (b.view === "waiting" ? 0 : 1) || b.updatedMs - a.updatedMs);
        needs = n;
        working = w;
        today = t.slice(0, 9);
        projects = p;
        syncModel(needsModel, needs);
        syncModel(workingModel, working);
        syncModel(todayModel, today);
        tick++;
    }

    Connections {
        target: sessions
        function onChanged() { board.rebuild() }
    }
    Connections {
        target: chat
        function onRunningIdsChanged() { board.rebuild() }
    }
    Connections {
        target: steering
        function onRequestsChanged() { board.rebuild() }
    }
    Component.onCompleted: rebuild()

    readonly property string summary: {
        const parts = [];
        if (needs.length)
            parts.push(qsTr("%n need you", "", needs.length));
        if (working.length)
            parts.push(qsTr("%n working", "", working.length));
        if (today.length)
            parts.push(qsTr("%n done in the last day", "", today.length));
        return parts.length ? parts.join("  ·  ") : qsTr("All quiet. Start a chat below.");
    }

    // Cards as wide as a comfortable reading line, as many as fit.
    readonly property int columns: Math.max(1, Math.floor((flick.width - 2 * Style.pad) / (Style.base * 26)))

    // Every card in reading order: needs you, working, last 24 hours.
    function cards() {
        const out = [];
        for (const rep of [needsGrid, workingGrid, todayGrid])
            for (let k = 0; k < rep.count; ++k)
                if (rep.itemAt(k))
                    out.push(rep.itemAt(k));
        return out;
    }
    function focusFirst() {
        const all = cards();
        if (all.length)
            focusCard(all[0]);
        else
            flick.forceActiveFocus();
    }
    function focusCard(c) {
        c.forceActiveFocus();
        // Keep it in view.
        const p = c.mapToItem(column, 0, 0);
        if (p.y < flick.contentY)
            flick.contentY = Math.max(0, p.y - Style.pad);
        else if (p.y + c.height > flick.contentY + flick.height)
            flick.contentY = Math.min(flick.contentHeight - flick.height, p.y + c.height - flick.height + Style.pad * 3);
    }
    function moveFrom(c, step) {
        const all = cards();
        const at = all.indexOf(c);
        if (at < 0)
            return;
        focusCard(all[Math.max(0, Math.min(all.length - 1, at + step))]);
    }
    // Esc in a card's box comes back to the card.
    readonly property bool activeFocusInside: board.activeFocus || flick.activeFocus || cards().some(c => c.activeFocus)
    function leaveBox() {
        return cards().some(c => c.leaveBox());
    }

    Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight + Style.pad * 4
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: Style.flickDeceleration
        maximumFlickVelocity: Style.maxFlickVelocity
        ScrollBar.vertical: Style.CalmScrollBar {}

        Style.WheelArea {
            flick: flick
        }

        ColumnLayout {
            id: column
            x: Style.pad * 2
            y: Style.pad * 2
            width: flick.width - Style.pad * 4
            spacing: Style.gap * 2

            // ---- Header -----------------------------------------------------
            RowLayout {
                Layout.fillWidth: true
                spacing: Style.gap * 2
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Text {
                        text: qsTr("Board")
                        color: Style.text
                        font.family: Style.uiFont
                        font.pixelSize: Math.round(Style.base * 1.8)
                        font.weight: Font.Medium
                        font.letterSpacing: Style.letterSpacing
                    }
                    Text {
                        Layout.fillWidth: true
                        text: board.summary
                        color: board.needs.length ? theme.attention : Style.dim
                        wrapMode: Text.Wrap
                        font.family: Style.uiFont
                        font.pixelSize: Style.title
                        font.letterSpacing: Style.letterSpacing
                    }
                }
                QuietButton {
                    text: qsTr("+ Several chats")
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("Start up to 3 chats in one project at once, each with its own task (Ctrl+Shift+N)")
                    onClicked: board.openFleet(win.folder)
                }
                QuietButton {
                    primary: true
                    text: qsTr("+ New chat")
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("In %1 (Ctrl+N)").arg(Style.shortPath(win.folder || Style.home))
                    onClicked: board.newChatRequested(win.folder)
                }
            }

            // ---- Needs you ----------------------------------------------------
            SectionLabel {
                Layout.fillWidth: true
                visible: board.needs.length > 0
                text: qsTr("Needs you")
                tone: theme.attention
            }
            GridLayout {
                Layout.fillWidth: true
                visible: board.needs.length > 0
                columns: board.columns
                columnSpacing: Style.gap * 2
                rowSpacing: Style.gap * 2
                Repeater {
                    id: needsGrid
                    model: needsModel
                    delegate: BoardCard {
                        required property string json
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        Layout.preferredWidth: 1
                        item: JSON.parse(json)
                        tick: board.tick
                        onOpen: board.openRequested(item.file, item.cwd)
                        onAskSteering: steeringDialog.open()
                        onMove: step => board.moveFrom(this, step)
                        onMoveRow: step => board.moveFrom(this, step * board.columns)
                    }
                }
            }

            // ---- Working ------------------------------------------------------
            SectionLabel {
                Layout.fillWidth: true
                visible: board.working.length > 0
                text: qsTr("Working")
            }
            GridLayout {
                Layout.fillWidth: true
                visible: board.working.length > 0
                columns: board.columns
                columnSpacing: Style.gap * 2
                rowSpacing: Style.gap * 2
                Repeater {
                    id: workingGrid
                    model: workingModel
                    delegate: BoardCard {
                        required property string json
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        Layout.preferredWidth: 1
                        item: JSON.parse(json)
                        tick: board.tick
                        onOpen: board.openRequested(item.file, item.cwd)
                        onAskSteering: steeringDialog.open()
                        onMove: step => board.moveFrom(this, step)
                        onMoveRow: step => board.moveFrom(this, step * board.columns)
                    }
                }
            }

            // ---- Earlier today ------------------------------------------------
            SectionLabel {
                Layout.fillWidth: true
                visible: board.today.length > 0
                text: qsTr("Last 24 hours")
            }
            GridLayout {
                Layout.fillWidth: true
                visible: board.today.length > 0
                columns: board.columns
                columnSpacing: Style.gap * 2
                rowSpacing: Style.gap * 2
                Repeater {
                    id: todayGrid
                    model: todayModel
                    delegate: BoardCard {
                        required property string json
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        Layout.preferredWidth: 1
                        item: JSON.parse(json)
                        tick: board.tick
                        onOpen: board.openRequested(item.file, item.cwd)
                        onMove: step => board.moveFrom(this, step)
                        onMoveRow: step => board.moveFrom(this, step * board.columns)
                    }
                }
            }

            // ---- Start something ----------------------------------------------
            SectionLabel {
                Layout.fillWidth: true
                visible: board.projects.length > 0
                text: qsTr("Start a new chat in")
            }
            Flow {
                Layout.fillWidth: true
                spacing: Style.gap
                visible: board.projects.length > 0
                Repeater {
                    model: board.projects
                    delegate: QuietButton {
                        required property var modelData
                        text: "+ " + modelData.project
                        ToolTip.visible: hovered
                        ToolTip.text: Style.shortPath(modelData.cwd)
                        onClicked: board.newChatRequested(modelData.cwd)
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                Layout.topMargin: Style.gap
                text: qsTr("j k or arrows move  ·  Enter opens  ·  t tell it  ·  s stop  ·  f terminal  ·  ? all keys")
                color: Style.faint
                wrapMode: Text.Wrap
                font.family: Style.uiFont
                font.pixelSize: Style.small
                font.letterSpacing: Style.letterSpacing
            }
        }
    }

    // Steering terminal chats changes a Claude Code settings file, so it
    // says exactly what it does and asks first.
    Dialog {
        id: steeringDialog
        modal: true
        anchors.centerIn: parent
        width: Math.min(parent.width - 2 * Style.pad, Style.base * 36)
        title: qsTr("Stop, steer and answer terminal chats?")
        standardButtons: Dialog.Cancel | Dialog.Ok
        onAccepted: {
            if (steering.install())
                win.toast(qsTr("On. It works for chats you start from now."));
        }
        contentItem: ColumnLayout {
            spacing: Style.gap
            BodyText {
                Layout.fillWidth: true
                text: qsTr("Vigil adds two small hooks to ~/.claude/settings.json.\n\n•  Before each step, Claude Code asks Vigil if you pressed Stop or gave a new direction.\n•  When Claude needs your OK, you can Allow or Deny it on the board. Vigil never allows anything by itself. If you don't answer within a minute, or Vigil is closed, it asks in its terminal as usual.")
            }
            BodyText {
                Layout.fillWidth: true
                color: Style.dim
                text: qsTr("A copy of the file is kept as settings.json.vigil-backup. It works for chats started after this. Turn it off any time in Aa → Terminal chats.")
            }
        }
    }

    // Notes for terminal chats are picked up by Claude, so re-read them now
    // and then.
    Timer {
        interval: 2000
        repeat: true
        running: board.visible && board.working.length > 0
        onTriggered: board.tick++
    }
}
