import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// The list of Claude Code chats, grouped by project, newest project first.
Rectangle {
    id: sidebar
    color: Style.panel
    // Narrow and steady, so the chat gets the room.
    Layout.maximumWidth: Style.sidebarWidth

    signal openRequested(string file, string cwd)
    signal boardRequested()
    signal helpRequested()
    signal settingsRequested()

    readonly property bool activeFocusInside: list.activeFocus || search.activeFocus

    function focusList() { list.forceActiveFocus() }
    function focusSearch() {
        search.forceActiveFocus();
        search.selectAll();
    }

    // Groups the chats by project (projects ordered by their newest chat),
    // keeping newest first inside each, and filters by the search words.
    function rows() {
        const words = search.text.trim().toLowerCase().split(/\s+/).filter(w => w.length);
        const groups = [];
        const byProject = {};
        for (const s of sessions.sessions) {
            const hay = (s.title + " " + s.project).toLowerCase();
            if (words.some(w => hay.indexOf(w) < 0))
                continue;
            const key = s.project || qsTr("Other");
            if (!byProject[key]) {
                byProject[key] = [];
                groups.push(key);
            }
            byProject[key].push(s);
        }
        // Each chat is followed by its helper agents, indented, when it is
        // open (see agentsShown). Every row carries the same keys, which a
        // ListModel needs.
        const out = [];
        const open = [];
        for (const g of groups)
            for (const s of byProject[g]) {
                const agents = s.agents || [];
                if (agentsShown(s, agents))
                    open.push(s.id);
                out.push({ id: s.id, file: s.file, cwd: s.cwd, project: g, title: s.title,
                           view: Style.chatState(s), doing: s.doing || "",
                           updatedMs: s.updatedMs, live: s.live, depth: 0, chatId: s.id,
                           agentCount: agents.length, agentsLive: agents.filter(a => a.live).length,
                           finished: true, agentModel: "" });
                if (!agentsShown(s, agents))
                    continue;
                for (const a of agents)
                    out.push({ id: "agent:" + a.id, file: a.file, cwd: s.cwd, project: g, title: a.title,
                               view: a.live ? "working" : a.finished ? "done" : "idle", doing: "",
                               updatedMs: a.updatedMs, live: a.live, depth: 1, chatId: s.id,
                               agentCount: 0, agentsLive: 0, finished: a.finished, agentModel: a.model });
            }
        openChats = open;
        return out;
    }
    // Chats whose helper agents are showing, for the ▾/▸ marks.
    property var openChats: []

    // Which chats show their helper agents: the ones you opened or closed
    // by hand, else the chat you are looking at (or one of its agents), and
    // any chat whose agents are working right now.
    property var agentToggles: ({})
    function agentsShown(s, agents) {
        if (agents.length === 0)
            return false;
        if (agentToggles[s.id] !== undefined)
            return agentToggles[s.id];
        return s.file === transcript.file || agents.some(a => a.file === transcript.file || a.live);
    }
    function toggleAgents(chatId, open) {
        const t = Object.assign({}, agentToggles);
        t[chatId] = open;
        agentToggles = t;
        sync();
    }

    // Updates rows in place when the order is unchanged, so a live chat
    // ticking along doesn't make the list jump.
    function sync() {
        const next = rows();
        let same = next.length === model.count;
        for (let i = 0; same && i < next.length; ++i)
            same = model.get(i).id === next[i].id;
        if (same) {
            for (let i = 0; i < next.length; ++i)
                model.set(i, next[i]);
            return;
        }
        const y = list.contentY;
        model.clear();
        for (const r of next)
            model.append(r);
        list.contentY = y;
        list.currentIndex = indexOfFile(transcript.file);
    }

    function indexOfFile(file) {
        for (let i = 0; i < model.count; ++i)
            if (model.get(i).file === file)
                return i;
        return -1;
    }

    function openAt(i) {
        if (i < 0 || i >= model.count)
            return;
        list.currentIndex = i;
        const r = model.get(i);
        openRequested(r.file, r.cwd);
    }

    ListModel { id: model }

    Connections {
        target: sessions
        function onChanged() { sidebar.sync() }
    }
    Connections {
        target: chat
        function onRunningIdsChanged() { sidebar.sync() }
    }
    Connections {
        target: transcript
        // Opening a chat may show or hide helper agents, so rebuild first.
        function onLoaded() {
            sidebar.sync();
            list.currentIndex = sidebar.indexOfFile(transcript.file);
        }
    }
    Component.onCompleted: sync()

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Style.pad
            Layout.rightMargin: 6
            Layout.topMargin: 6
            spacing: 4

            Text {
                Layout.fillWidth: true
                text: qsTr("Chats")
                color: Style.text
                font.family: Style.uiFont
                font.pixelSize: Style.title
                font.weight: Font.Medium
                font.letterSpacing: Style.letterSpacing
            }
            QuietButton {
                compact: true
                text: "Aa"
                ToolTip.visible: hovered
                ToolTip.text: qsTr("Text size and font")
                onClicked: sidebar.settingsRequested()
            }
            QuietButton {
                compact: true
                text: "?"
                ToolTip.visible: hovered
                ToolTip.text: qsTr("Keyboard shortcuts")
                onClicked: sidebar.helpRequested()
            }
        }

        TextField {
            id: search
            Layout.fillWidth: true
            Layout.leftMargin: 8
            Layout.rightMargin: 8
            Layout.topMargin: 6
            Layout.bottomMargin: 4
            placeholderText: qsTr("Search chats")
            font.family: Style.uiFont
            font.pixelSize: Style.base
            topPadding: 6
            bottomPadding: 6
            implicitHeight: Style.rowHeight
            // One ruled line, like the message box.
            background: Item {
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 1
                    color: search.activeFocus ? theme.accent : Style.line
                }
            }
            onTextChanged: sidebar.sync()
            Keys.onDownPressed: list.forceActiveFocus()
            Keys.onReturnPressed: {
                sidebar.openAt(0);
                list.forceActiveFocus();
            }
        }

        // The board: every chat at a glance. Says how many need you, in words.
        Rectangle {
            id: boardRow
            Layout.fillWidth: true
            Layout.topMargin: 2
            implicitHeight: Style.rowHeight
            readonly property bool current: win.page === "board"
            color: current ? Style.selected : boardMouse.containsMouse ? Style.hover : "transparent"
            Rectangle {
                width: 3
                height: parent.height
                color: theme.accent
                visible: boardRow.current
            }
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Style.pad
                anchors.rightMargin: Style.pad
                spacing: Style.gap
                Text {
                    text: qsTr("Board")
                    color: Style.text
                    font.family: Style.uiFont
                    font.pixelSize: Style.base
                    font.weight: boardRow.current ? Font.DemiBold : Font.Medium
                    font.letterSpacing: Style.letterSpacing
                }
                Item { Layout.fillWidth: true }
                InkMark {
                    visible: sessions.needsYouCount > 0
                    filled: true
                    tone: theme.attention
                }
                Text {
                    text: sessions.needsYouCount > 0 ? qsTr("%n need you", "", sessions.needsYouCount)
                          : sessions.workingCount + (chat.runningIds || []).length > 0 ? qsTr("working") : ""
                    color: sessions.needsYouCount > 0 ? theme.attention : Style.dim
                    font.family: Style.uiFont
                    font.pixelSize: Style.small
                    font.weight: sessions.needsYouCount > 0 ? Font.DemiBold : Font.Normal
                }
            }
            MouseArea {
                id: boardMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                ToolTip.visible: containsMouse
                ToolTip.delay: 500
                ToolTip.text: qsTr("Every chat at a glance (Ctrl+H)")
                onClicked: sidebar.boardRequested()
            }
        }

        BodyText {
            Layout.fillWidth: true
            Layout.margins: Style.pad
            visible: sessions.error !== ""
            color: Style.warnText
            text: sessions.error
        }

        BodyText {
            Layout.fillWidth: true
            Layout.margins: Style.pad
            visible: model.count === 0 && sessions.error === ""
            color: Style.dim
            text: search.text.trim()
                  ? qsTr("No chats match “%1”.").arg(search.text.trim())
                  : qsTr("No chats yet. Start one with New chat, or run claude in a terminal.")
        }

        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: model
            currentIndex: -1
            boundsBehavior: Flickable.StopAtBounds
            flickDeceleration: Style.flickDeceleration
            maximumFlickVelocity: Style.maxFlickVelocity
            keyNavigationEnabled: false
            highlightMoveDuration: 0
            // Rows hold no state of their own, so they are safe to reuse.
            reuseItems: true
            ScrollBar.vertical: Style.CalmScrollBar {}
            activeFocusOnTab: true

            Style.WheelArea {
                id: wheelArea
                flick: list
            }

            Keys.onPressed: event => {
                if (event.key === Qt.Key_J || event.key === Qt.Key_Down) {
                    sidebar.openAt(Math.min(model.count - 1, currentIndex + 1));
                    event.accepted = true;
                } else if (event.key === Qt.Key_K || event.key === Qt.Key_Up) {
                    sidebar.openAt(Math.max(0, currentIndex - 1));
                    event.accepted = true;
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    sidebar.openAt(currentIndex);
                    event.accepted = true;
                } else if (event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp) {
                    // Pages scroll the list; they don't open chats on the way.
                    Style.scrollBy(list, wheelArea.glide, (event.key === Qt.Key_PageDown ? 0.85 : -0.85) * list.height, true);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Home) {
                    Style.scrollTo(list, wheelArea.glide, Style.minY(list), true);
                    event.accepted = true;
                } else if (event.key === Qt.Key_End) {
                    Style.scrollTo(list, wheelArea.glide, Style.maxY(list), true);
                    event.accepted = true;
                }
            }

            section.property: "project"
            section.delegate: Item {
                required property string section
                width: ListView.view.width
                height: sectionText.implicitHeight + 12
                Text {
                    id: sectionText
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: Style.pad
                    anchors.bottomMargin: 4
                    text: parent.section
                    elide: Text.ElideRight
                    color: Style.dim
                    font.family: Style.uiFont
                    font.pixelSize: Style.small
                    font.weight: Font.Medium
                    font.letterSpacing: Style.letterSpacing
                }
            }

            delegate: Rectangle {
                id: row
                required property int index
                required property string title
                required property string file
                required property string cwd
                required property double updatedMs
                required property bool live
                required property int depth
                required property string chatId
                required property int agentCount
                required property int agentsLive
                required property bool finished
                required property string agentModel
                required property string view
                required property string doing
                readonly property bool selected: win.page === "chat" && file === transcript.file
                readonly property bool needsYou: Style.needsYou(view)
                readonly property bool isAgent: depth > 0
                readonly property bool agentsOpen: agentCount > 0 && sidebar.openChats.indexOf(chatId) >= 0

                width: ListView.view.width
                height: Math.max(isAgent ? Style.buttonHeight + 6 : Style.rowHeight, body.implicitHeight + 10)
                color: selected ? Style.selected : rowMouse.containsMouse ? Style.hover : "transparent"
                Behavior on color { ColorAnimation { duration: 120 } }

                Rectangle {
                    width: 3
                    height: parent.height
                    color: theme.accent
                    visible: row.selected
                }
                Rectangle {
                    anchors.fill: parent
                    color: "transparent"
                    border.width: 2
                    border.color: theme.accent
                    radius: Math.min(4, theme.radius)
                    visible: list.activeFocus && list.currentIndex === row.index
                }

                // A thin tree line ties helper agents to their chat.
                Rectangle {
                    visible: row.isAgent
                    x: Style.pad + 3
                    width: 1
                    height: parent.height
                    color: Style.line
                }

                Column {
                    id: body
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: row.isAgent ? Style.pad + 14 : Style.pad
                    anchors.rightMargin: 14
                    spacing: 1

                    Text {
                        id: titleLine
                        width: parent.width
                        text: row.title
                        color: row.isAgent && !row.selected ? Style.dim : Style.text
                        font.family: Style.uiFont
                        font.pixelSize: row.isAgent ? Style.small : Style.base
                        font.weight: row.selected || row.needsYou ? Font.DemiBold : Font.Normal
                        font.letterSpacing: Style.letterSpacing
                        lineHeight: 1.2
                        wrapMode: Text.Wrap
                        maximumLineCount: row.isAgent ? 1 : 2
                        elide: Text.ElideRight
                    }
                    // What the chat needs, as a mark and a word, then when.
                    // A helper: working, done or stopped, and its model.
                    Row {
                        spacing: 6
                        StateTag {
                            chatState: row.view
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Text {
                            text: row.isAgent
                                  ? (row.view === "idle" ? qsTr("stopped") : "") + (row.agentModel ? (row.view === "idle" ? " · " : "") + row.agentModel : "")
                                  : (Style.chatStateWord(row.view) ? "· " : "") + Style.timeAgo(row.updatedMs)
                            color: Style.dim
                            font.family: Style.uiFont
                            font.pixelSize: Style.small
                            font.letterSpacing: Style.letterSpacing
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                    // "▾ 3 agents": shows or hides a chat's helper agents.
                    Text {
                        visible: row.agentCount > 0
                        z: 2
                        text: (row.agentsOpen ? "▾ " : "▸ ")
                              + (row.agentsLive > 0 ? qsTr("%n helpers working", "", row.agentsLive)
                                                    : qsTr("%n helpers", "", row.agentCount))
                        color: Style.dim
                        font.family: Style.uiFont
                        font.pixelSize: Style.small
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -6
                            cursorShape: Qt.PointingHandCursor
                            onClicked: sidebar.toggleAgents(row.chatId, !row.agentsOpen)
                        }
                    }
                }

                MouseArea {
                    id: rowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    // Long titles show in full on hover.
                    ToolTip.visible: containsMouse && titleLine.truncated
                    ToolTip.delay: 500
                    ToolTip.text: row.title
                    onClicked: {
                        sidebar.openAt(row.index);
                        list.forceActiveFocus();
                    }
                }
            }
        }

        QuietButton {
            Layout.fillWidth: true
            Layout.margins: 6
            text: qsTr("Hide list")
            compact: true
            ToolTip.visible: hovered
            ToolTip.text: "Ctrl+B"
            onClicked: win.setSidebar(false)
        }
    }
}
