import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QtQml.Models

// The list of Claude Code chats, grouped by project: projects with a chat
// that needs you first, each under its monogram badge, old chats folded
// into "Earlier". The layout itself comes from ChatList (C++).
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

    // The rows come from ChatList (C++): projects with a chat that needs
    // you first, then working ones; inside, needs you, working, then
    // newest; chats older than two days fold into "Earlier".
    function rows() {
        return chatList.rows(sessions.sessions, {
            query: search.text,
            running: chat.runningIds || [],
            asking: Object.keys(steering.requests || {}),
            collapsed: collapsed,
            openEarlier: openEarlier,
            agentToggles: agentToggles,
            current: transcript.file,
            now: Date.now()
        });
    }

    // Projects folded shut (remembered), and the ones whose "Earlier" is
    // open (only until Vigil closes), by group key.
    property var collapsed: {
        try {
            const v = JSON.parse(Style.settings.collapsedProjects);
            return Array.isArray(v) ? v : [];
        } catch (e) {
            return [];
        }
    }
    property var openEarlier: []
    function toggled(keys, key) {
        return keys.indexOf(key) >= 0 ? keys.filter(k => k !== key) : keys.concat([key]);
    }
    function toggleGroup(key) {
        Style.settings.collapsedProjects = JSON.stringify(toggled(collapsed, key));
        sync();
    }
    function toggleEarlier(key) {
        openEarlier = toggled(openEarlier, key);
        sync();
    }

    // Helper agents opened or closed by hand, by chat id. Without a toggle,
    // ChatList shows them for the open chat and for chats whose helpers work.
    property var agentToggles: ({})
    function toggleAgents(chatId, open) {
        const t = Object.assign({}, agentToggles);
        t[chatId] = open;
        agentToggles = t;
        sync();
    }
    function agentsOpenFor(index) {
        return index + 1 < rowModel.count && rowModel.get(index + 1).kind === "agent";
    }

    // Updates rows in place when the order is unchanged, so a live chat
    // ticking along doesn't make the list jump.
    function sync() {
        const next = rows();
        let same = next.length === rowModel.count;
        for (let i = 0; same && i < next.length; ++i)
            same = rowModel.get(i).id === next[i].id;
        if (same) {
            for (let i = 0; i < next.length; ++i)
                rowModel.set(i, next[i]);
            return;
        }
        const focusId = list.currentIndex >= 0 && list.currentIndex < rowModel.count ? rowModel.get(list.currentIndex).id : "";
        // Rows differ in height, so the list's origin moves as they are
        // measured: keep the top at the top, else the same distance down.
        const atTop = list.contentY <= Style.minY(list) + 1;
        const down = list.contentY - Style.minY(list);
        rowModel.clear();
        for (const r of next)
            rowModel.append(r);
        if (atTop)
            list.positionViewAtBeginning();
        else
            list.contentY = Style.minY(list) + down;
        // Keep the keyboard where it was (a folded project, say), else on
        // the open chat.
        let at = -1;
        for (let i = 0; focusId && i < rowModel.count; ++i)
            if (rowModel.get(i).id === focusId)
                at = i;
        list.currentIndex = at >= 0 ? at : indexOfFile(transcript.file);
    }

    function isChat(i) {
        const k = rowModel.get(i).kind;
        return k === "chat" || k === "agent";
    }
    function indexOfFile(file) {
        if (!file)
            return -1;
        for (let i = 0; i < rowModel.count; ++i)
            if (isChat(i) && rowModel.get(i).file === file)
                return i;
        return -1;
    }

    // Opens a chat, or folds or unfolds a project or its "Earlier".
    function openAt(i) {
        if (i < 0 || i >= rowModel.count)
            return;
        list.currentIndex = i;
        const r = rowModel.get(i);
        if (r.kind === "project")
            toggleGroup(r.group);
        else if (r.kind === "earlier")
            toggleEarlier(r.group);
        else
            openRequested(r.file, r.cwd);
    }
    // j/k and arrows: the next row of any kind; a chat opens as you land.
    function moveBy(step) {
        const i = Math.max(0, Math.min(rowModel.count - 1, list.currentIndex + step));
        list.currentIndex = i;
        list.positionViewAtIndex(i, ListView.Contain);
        if (isChat(i))
            openRequested(rowModel.get(i).file, rowModel.get(i).cwd);
    }
    // Alt+↑/↓, from anywhere: the chat above or below the open one,
    // skipping projects and helpers.
    function stepChat(step) {
        let i = indexOfFile(transcript.file);
        if (i < 0 || win.page !== "chat")
            i = step > 0 ? -1 : rowModel.count;
        for (i += step; i >= 0 && i < rowModel.count; i += step)
            if (rowModel.get(i).kind === "chat") {
                openAt(i);
                list.positionViewAtIndex(i, ListView.Contain);
                return true;
            }
        return false;
    }

    ListModel { id: rowModel }
    Timer {
        id: revealAgain
        interval: 120
        onTriggered: {
            const i = sidebar.indexOfFile(transcript.file);
            if (i >= 0)
                list.positionViewAtIndex(i, ListView.Contain);
        }
    }

    Connections {
        target: sessions
        function onChanged() { sidebar.sync() }
    }
    Connections {
        target: chat
        function onRunningIdsChanged() { sidebar.sync() }
    }
    Connections {
        target: steering
        function onRequestsChanged() { sidebar.sync() }
    }
    // Chats cross the two-day line as time passes.
    Connections {
        target: Style
        function onNowChanged() { sidebar.sync() }
    }
    Connections {
        target: transcript
        // Opening a chat may show or hide helper agents, so rebuild first.
        function onLoaded() {
            sidebar.sync();
            list.currentIndex = sidebar.indexOfFile(transcript.file);
            Qt.callLater(sidebar.revealCurrent);
        }
    }
    Connections {
        target: win
        function onPageChanged() { Qt.callLater(sidebar.revealCurrent) }
    }
    // The open chat in view, when you are looking at it.
    function revealCurrent() {
        const i = indexOfFile(transcript.file);
        if (win.page === "chat" && i >= 0) {
            list.currentIndex = i;
            list.positionViewAtIndex(i, ListView.Contain);
            // Rows above it may still be measuring; look once more.
            revealAgain.restart();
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
                for (let i = 0; i < rowModel.count; ++i)
                    if (rowModel.get(i).kind === "chat") {
                        sidebar.openAt(i);
                        break;
                    }
                list.forceActiveFocus();
            }
        }

        // The board: every chat at a glance. A card of its own at the top,
        // saying in big words how many chats need you.
        Rectangle {
            id: boardRow
            Layout.fillWidth: true
            Layout.leftMargin: 8
            Layout.rightMargin: 8
            Layout.topMargin: 6
            Layout.bottomMargin: 4
            implicitHeight: boardBody.implicitHeight + 2 * Style.gap + 4
            readonly property bool current: win.page === "board"
            readonly property int need: sessions.needsYouCount
            readonly property int working: sessions.workingCount + (chat.runningIds || []).length
            radius: Style.radius
            color: current ? Style.selected
                   : boardHover.hovered ? Style.hover
                   : need > 0 ? Qt.tint(Style.raised, Style.tint(theme.attention, 0.07)) : Style.raised
            border.width: 1
            border.color: need > 0 ? Style.tint(theme.attention, 0.5) : Style.line
            Rectangle {
                width: 4
                radius: 2
                height: parent.height - 2 * Math.max(2, boardRow.radius)
                anchors.verticalCenter: parent.verticalCenter
                color: boardRow.current ? theme.accent : theme.attention
                visible: boardRow.current || boardRow.need > 0
            }
            RowLayout {
                id: boardBody
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Style.pad + 2
                anchors.rightMargin: Style.pad
                spacing: Style.gap
                // Four small squares: the board's cards.
                Grid {
                    columns: 2
                    spacing: 3
                    Repeater {
                        model: 4
                        Rectangle {
                            width: Math.round(Style.base * 0.5)
                            height: width
                            radius: 1
                            color: "transparent"
                            border.width: 1
                            border.color: boardRow.current ? Style.text : Style.dim
                        }
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Text {
                        text: qsTr("Board")
                        color: Style.text
                        font.family: Style.uiFont
                        font.pixelSize: Style.title
                        font.weight: Font.DemiBold
                        font.letterSpacing: Style.letterSpacing
                    }
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: boardRow.working > 0 ? qsTr("%n working", "", boardRow.working) : qsTr("Every chat at a glance")
                        color: Style.dim
                        font.family: Style.uiFont
                        font.pixelSize: Style.small
                        font.letterSpacing: Style.letterSpacing
                    }
                }
                // "◆ 3 need you", large, when any do.
                InkMark {
                    visible: boardRow.need > 0
                    filled: true
                    tone: theme.attention
                    size: Math.round(Style.base * 0.6)
                }
                Text {
                    visible: boardRow.need > 0
                    text: boardRow.need
                    color: theme.attention
                    font.family: Style.uiFont
                    font.pixelSize: Math.round(Style.title * 1.25)
                    font.weight: Font.Bold
                }
                Text {
                    visible: boardRow.need > 0
                    text: qsTr("need you", "", boardRow.need)
                    color: theme.attention
                    font.family: Style.uiFont
                    font.pixelSize: Style.small
                    font.weight: Font.DemiBold
                    font.letterSpacing: Style.letterSpacing
                }
            }
            HoverHandler {
                id: boardHover
                cursorShape: Qt.PointingHandCursor
            }
            TapHandler { onTapped: sidebar.boardRequested() }
            ToolTip.visible: boardHover.hovered
            ToolTip.delay: 500
            ToolTip.text: qsTr("Every chat at a glance (Ctrl+H)")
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
            visible: rowModel.count === 0 && sessions.error === ""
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
            model: rowModel
            currentIndex: -1
            boundsBehavior: Flickable.StopAtBounds
            flickDeceleration: Style.flickDeceleration
            maximumFlickVelocity: Style.maxFlickVelocity
            keyNavigationEnabled: false
            highlightMoveDuration: 0
            // The list scrolls only when you move in it (moveBy, stepChat)
            // or open a chat, never by itself while rows are measured.
            highlightFollowsCurrentItem: false
            // Rows hold no state of their own, so they are safe to reuse.
            reuseItems: true
            ScrollBar.vertical: Style.CalmScrollBar {}
            activeFocusOnTab: true

            Style.WheelArea {
                id: wheelArea
                flick: list
            }

            Keys.onPressed: event => {
                const r = currentIndex >= 0 && currentIndex < rowModel.count ? rowModel.get(currentIndex) : null;
                if (event.modifiers & Qt.AltModifier)
                    return;  // Alt+↑/↓ belong to the window
                if (event.key === Qt.Key_J || event.key === Qt.Key_Down) {
                    sidebar.moveBy(1);
                } else if (event.key === Qt.Key_K || event.key === Qt.Key_Up) {
                    sidebar.moveBy(-1);
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                    sidebar.openAt(currentIndex);
                } else if ((event.key === Qt.Key_Left || event.key === Qt.Key_H) && r) {
                    // Fold the project you are in, landing on its header.
                    if (r.kind === "project") {
                        if (!r.collapsed)
                            sidebar.toggleGroup(r.group);
                    } else if (r.kind === "earlier" && r.earlierOpen) {
                        sidebar.toggleEarlier(r.group);
                    } else {
                        for (let i = currentIndex; i >= 0; --i)
                            if (rowModel.get(i).kind === "project") {
                                currentIndex = i;
                                break;
                            }
                    }
                } else if ((event.key === Qt.Key_Right || event.key === Qt.Key_L) && r) {
                    if (r.kind === "project" && r.collapsed)
                        sidebar.toggleGroup(r.group);
                    else if (r.kind === "earlier" && !r.earlierOpen)
                        sidebar.toggleEarlier(r.group);
                } else if (event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp) {
                    // Pages scroll the list; they don't open chats on the way.
                    Style.scrollBy(list, wheelArea.glide, (event.key === Qt.Key_PageDown ? 0.85 : -0.85) * list.height, true);
                } else if (event.key === Qt.Key_Home) {
                    Style.scrollTo(list, wheelArea.glide, Style.minY(list), true);
                } else if (event.key === Qt.Key_End) {
                    Style.scrollTo(list, wheelArea.glide, Style.maxY(list), true);
                } else {
                    return;
                }
                event.accepted = true;
            }

            // One look per kind of row; each is reused as you scroll.
            delegate: DelegateChooser {
                role: "kind"
                DelegateChoice {
                    roleValue: "project"
                    SidebarGroupHeader {
                        required property string group
                        onClicked: {
                            list.currentIndex = index;
                            sidebar.toggleGroup(group);
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "chat"
                    SidebarRow {
                        agentsOpen: (sidebar.agentToggles, rowModel.count, sidebar.agentsOpenFor(index))
                        onClicked: {
                            sidebar.openAt(index);
                            list.forceActiveFocus();
                        }
                        onAgentsToggled: open => sidebar.toggleAgents(chatId, open)
                    }
                }
                DelegateChoice {
                    roleValue: "agent"
                    SidebarRow {
                        onClicked: {
                            sidebar.openAt(index);
                            list.forceActiveFocus();
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "earlier"
                    Item {
                        id: fold
                        required property int index
                        required property string group
                        required property int hue
                        required property int earlierCount
                        required property bool earlierOpen
                        readonly property bool focused: ListView.isCurrentItem && list.activeFocus
                        width: ListView.view.width
                        height: Style.buttonHeight + 8
                        Rectangle {
                            anchors.fill: parent
                            color: foldHover.hovered ? Style.hover : "transparent"
                        }
                        Rectangle {
                            x: Style.spineX
                            width: 2
                            height: fold.earlierOpen ? parent.height : parent.height / 2
                            color: Style.tint(Style.projectTone(fold.hue), 0.45)
                        }
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 1
                            visible: fold.focused
                            color: "transparent"
                            radius: Math.min(4, theme.radius)
                            border.width: 1
                            border.color: Style.tint(theme.accent, 0.8)
                        }
                        Text {
                            x: Style.listIndent
                            anchors.verticalCenter: parent.verticalCenter
                            text: (fold.earlierOpen ? "▾  " : "▸  ") + qsTr("Earlier (%1)").arg(fold.earlierCount)
                            color: Style.dim
                            font.family: Style.uiFont
                            font.pixelSize: Style.small
                            font.weight: Font.Medium
                            font.letterSpacing: Style.letterSpacing
                        }
                        HoverHandler {
                            id: foldHover
                            cursorShape: Qt.PointingHandCursor
                        }
                        TapHandler {
                            onTapped: {
                                list.currentIndex = fold.index;
                                sidebar.toggleEarlier(fold.group);
                            }
                        }
                        ToolTip.visible: foldHover.hovered
                        ToolTip.delay: 600
                        ToolTip.text: fold.earlierOpen ? qsTr("Hide chats older than two days")
                                                       : qsTr("Show chats older than two days")
                    }
                }
            }
        }

        // The footer: how much you have used, and hiding the list.
        RowLayout {
            Layout.fillWidth: true
            Layout.margins: 6
            spacing: 6
            QuietButton {
                Layout.fillWidth: true
                text: qsTr("Usage")
                compact: true
                ToolTip.visible: hovered
                ToolTip.text: qsTr("How much you used Claude today and this week (/usage)")
                onClicked: win.showUsage()
            }
            QuietButton {
                Layout.fillWidth: true
                text: qsTr("Hide list")
                compact: true
                ToolTip.visible: hovered
                ToolTip.text: "Ctrl+B"
                onClicked: win.setSidebar(false)
            }
        }
    }
}
