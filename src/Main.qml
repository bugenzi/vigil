import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Vigil: Claude Code chats on the left, the open chat in the middle, and
// what it changed on the right (work log and git). This file holds the
// layout, the window-wide state, and every keyboard shortcut.
ApplicationWindow {
    id: win
    width: 1280
    height: 760
    minimumWidth: 800
    minimumHeight: 520
    visible: true
    title: transcript.title ? qsTr("%1 — Vigil").arg(transcript.title) : qsTr("Vigil")
    color: Style.window

    Material.theme: Material.Dark
    Material.accent: theme.accent
    Material.background: Style.panel
    Material.foreground: Style.text
    Material.roundedScale: theme.radius

    font.family: Style.uiFont
    font.pixelSize: Style.base
    font.letterSpacing: Style.letterSpacing

    // Too narrow for chat and changes side by side: show one at a time.
    readonly property bool narrow: width < 1100
    // "chat" or "changes": which one shows in narrow mode, and which one
    // Tab and Ctrl+1/2 last moved to.
    property string view: "chat"
    // "board": every chat as a card, by what it needs from you (the start
    // page), or "chat": one chat and its changes. `vigil <folder>` starts
    // on a chat.
    property string page: startFolder ? "chat" : "board"
    onPageChanged: markOpenSeen()
    property bool sidebarOpen: Style.settings.sidebarOpen
    // The graph filling the whole window (G, Esc to come back).
    property bool bigGraph: false
    property alias bigLayer: bigLayerItem

    // The folder the open chat runs in. It stays put after "New chat", so a
    // new chat starts in the same project.
    property string folder: ""
    onFolderChanged: reloadSkills()

    // Every skill Claude can use in this folder (see Launcher::skills).
    property var skills: []
    function reloadSkills() { skills = launcher.skills(folder) }
    // The skill called `name` ("/name", "plugin:name" and "prefix:name"
    // all work), or null when it is not a skill on this machine.
    function skillInfo(name) {
        name = (name || "").replace(/^\//, "");
        if (!name)
            return null;
        let hit = skills.find(s => s.name === name);
        if (!hit && name.includes(":"))
            hit = skills.find(s => s.name === name.split(":").pop());
        return hit || null;
    }
    // Session id we are waiting to appear after starting a new chat.
    property string pendingSession: ""
    property bool startPicked: false

    // True while the user types into a field, so single-letter shortcuts
    // don't steal their keys.
    readonly property bool typing: activeFocusItem !== null && activeFocusItem.cursorPosition !== undefined
                                   && activeFocusItem.readOnly !== true
    readonly property bool overlayOpen: help.opened || usagePanel.opened || settingsPopup.opened || imageViewer.opened || chatPane.dialogOpen

    // A picture, large. `list` is every picture to flip through (the open
    // chat's when left out).
    function showImage(path, list) {
        imageViewer.show(path, list || transcript.allImages());
    }

    // repo.path follows win.folder through RightPane, which falls back to
    // the repository of the files Claude edited when the folder has none.

    Connections {
        target: transcript
        function onCwdChanged() {
            if (transcript.cwd)
                win.folder = transcript.cwd;
        }
    }

    Connections {
        target: sessions
        function onChanged() {
            win.pickStartChat();
            win.resolvePending();
            win.markOpenSeen();
        }
    }

    // The chat on screen is read: what Claude says while you watch never
    // shows up as "Your turn".
    function markOpenSeen() {
        if (page === "chat" && win.active && transcript.sessionId && !transcript.isAgent)
            sessions.markSeen(transcript.sessionId);
    }
    onActiveChanged: markOpenSeen()
    Connections {
        target: transcript
        function onLoaded() { win.markOpenSeen() }
    }

    // Each chat runs on its own; the open one is what the chat pane shows.
    Binding {
        target: chat
        property: "current"
        value: transcript.sessionId
    }

    Connections {
        target: chat
        function onSessionStarted(id) {
            if (id && id !== transcript.sessionId) {
                win.pendingSession = id;
                win.resolvePending();
                if (win.pendingSession)
                    sessions.refresh();
            }
        }
    }

    Connections {
        target: repo
        function onCommitted(hash) {
            win.toast(qsTr("Committed %1").arg(hash));
        }
    }

    Component.onCompleted: {
        reloadSkills();
        pickStartChat();
        // Keyboard first: the board opens with its top card in focus.
        if (page === "board")
            Qt.callLater(boardPane.focusFirst);
        // For screenshots: VIGIL_SHOW_IMAGE=<n> opens the open chat's nth
        // picture (1 is the first) in the viewer.
        if (devOpen === "usage")
            Qt.callLater(showUsage);
        if (devOpen === "fleet")
            Qt.callLater(() => boardPane.openFleet(folder));
        // VIGIL_OPEN=chat:<session id> opens that chat.
        if (devOpen.startsWith("chat:")) {
            const s = sessions.find(devOpen.slice(5));
            if (s.file)
                Qt.callLater(() => win.openChat(s.file, s.cwd));
        }
        // VIGIL_OPEN=steps:<session id> opens that chat with every run of
        // steps unfolded.
        if (devOpen.startsWith("steps:")) {
            const s = sessions.find(devOpen.slice(6));
            if (s.file) {
                Qt.callLater(() => win.openChat(s.file, s.cwd));
                devStepsTimer.start();
            }
        }
        // VIGIL_OPEN=type:<session id>:<text> opens that chat and types
        // the text into its box ("/" shows the suggestions).
        if (devOpen.startsWith("type:")) {
            const parts = devOpen.split(":");
            const s = sessions.find(parts[1]);
            if (s.file) {
                Qt.callLater(() => win.openChat(s.file, s.cwd));
                devTypeTimer.text = parts.slice(2).join(":");
                devTypeTimer.start();
            }
        }
        // VIGIL_OPEN=map, or replay:<step>, shows the map in big view.
        // tell:<file> picks that file (relative to the project) and opens
        // the tell box, as if you pressed t on it.
        if (devOpen === "map" || devOpen.startsWith("replay") || devOpen.startsWith("tell:"))
            Qt.callLater(() => {
                rightPane.showGraph();
                bigGraph = true;
                if (devOpen.startsWith("replay"))
                    Qt.callLater(() => rightPane.mapView.startReplay(parseInt(devOpen.split(":")[1] || "0")));
                if (devOpen.startsWith("tell:"))
                    Qt.callLater(() => {
                        const map = rightPane.mapView;
                        map.selected = map.root + "/" + devOpen.slice(5);
                        map.tell();
                    });
            });
        if (devShowImage > 0)
            Qt.callLater(() => {
                const all = transcript.allImages();
                if (all.length)
                    showImage(all[Math.min(devShowImage, all.length) - 1], all);
            });
    }

    function pickStartChat() {
        if (startPicked || sessions.sessions.length === 0)
            return;
        startPicked = true;
        let pick = sessions.sessions[0];
        if (startFolder) {
            const wanted = String(startFolder).replace(/\/+$/, "");
            for (const s of sessions.sessions) {
                if (s.cwd === wanted) {
                    pick = s;
                    break;
                }
            }
        }
        // Loaded behind the board, so Ctrl+H or a click shows it at once;
        // `vigil <folder>` opens it on screen.
        if (startFolder)
            openChat(pick.file, pick.cwd);
        else {
            folder = pick.cwd || folder;
            transcript.load(pick.file);
        }
    }

    function resolvePending() {
        if (!pendingSession)
            return;
        const found = sessions.find(pendingSession);
        if (found && found.file) {
            pendingSession = "";
            if (transcript.file !== found.file)
                transcript.load(found.file);
        }
    }

    function openChat(file, cwd) {
        page = "chat";
        if (cwd)
            folder = cwd;
        if (file !== transcript.file)
            transcript.load(file);
        if (narrow)
            view = "chat";
    }

    function newChat() {
        page = "chat";
        chat.newChat();
        transcript.load("");
        view = "chat";
        chatPane.focusComposer();
    }
    // A new chat in another project (from the board).
    function newChatIn(cwd) {
        if (cwd)
            folder = cwd;
        newChat();
    }
    function showBoard() {
        page = "board";
        bigGraph = false;
        boardPane.focusFirst();
    }

    // Shows one file's story in the work log, switching to the right pane
    // when narrow.
    function showFile(absPath) {
        bigGraph = false;
        rightPane.showWork(absPath);
        view = "changes";
    }

    // Scrolls the chat to one row (from "Show in chat" in the work log).
    function showChatRow(row) {
        bigGraph = false;
        view = "chat";
        chatPane.showRow(row);
    }

    function focusChat() {
        view = "chat";
        chatPane.focusList();
    }
    function focusChanges() {
        view = "changes";
        rightPane.focusList();
    }
    function cyclePane() {
        if (page === "board") {
            if (sidebar.activeFocusInside || !sidebarOpen)
                boardPane.focusFirst();
            else
                sidebar.focusList();
            return;
        }
        if (sidebar.activeFocusInside)
            focusChat();
        else if (chatPane.activeFocusInside)
            focusChanges();
        else if (sidebarOpen)
            sidebar.focusList();
        else
            focusChat();
    }

    function toast(text) {
        toastText.text = text;
        toastBox.shown = true;
        toastTimer.restart();
    }

    // How much you have used Claude Code (the Usage button, /usage).
    function showUsage() { usagePanel.open() }

    function setSidebar(open) {
        Style.settings.sidebarOpen = open;
    }

    // ---- Keyboard ----------------------------------------------------------

    Shortcut {
        sequence: "?"
        context: Qt.ApplicationShortcut
        enabled: !win.typing
        onActivated: help.opened ? help.close() : help.open()
    }
    Shortcut {
        sequence: "Q"
        context: Qt.ApplicationShortcut
        enabled: !win.typing && !win.overlayOpen
        onActivated: Qt.quit()
    }
    Shortcut {
        sequence: "G"
        context: Qt.ApplicationShortcut
        enabled: !win.typing && !win.overlayOpen && win.page === "chat"
        onActivated: {
            rightPane.showGraph();
            win.bigGraph = !win.bigGraph;
        }
    }
    Shortcut {
        sequence: "Ctrl+H"
        context: Qt.ApplicationShortcut
        onActivated: win.page === "board" && transcript.file ? win.page = "chat" : win.showBoard()
    }
    Shortcut {
        sequence: "Ctrl+N"
        context: Qt.ApplicationShortcut
        onActivated: win.newChat()
    }
    Shortcut {
        sequence: "Ctrl+Shift+N"
        context: Qt.ApplicationShortcut
        enabled: !win.overlayOpen
        onActivated: {
            win.showBoard();
            boardPane.openFleet(win.folder);
        }
    }
    Shortcut {
        sequence: "Ctrl+B"
        context: Qt.ApplicationShortcut
        onActivated: win.setSidebar(!win.sidebarOpen)
    }
    Shortcut {
        sequence: "Ctrl+1"
        context: Qt.ApplicationShortcut
        onActivated: win.focusChat()
    }
    Shortcut {
        sequence: "Ctrl+2"
        context: Qt.ApplicationShortcut
        onActivated: win.focusChanges()
    }
    Shortcut {
        sequence: "Tab"
        context: Qt.ApplicationShortcut
        enabled: !win.typing && !win.overlayOpen
        onActivated: win.cyclePane()
    }
    Shortcut {
        sequence: "Ctrl+K"
        context: Qt.ApplicationShortcut
        onActivated: {
            win.setSidebar(true);
            sidebar.focusSearch();
        }
    }
    // The chat below or above the open one, from anywhere, even while
    // typing (Alt with an arrow types nothing).
    Shortcut {
        sequence: "Alt+Down"
        context: Qt.ApplicationShortcut
        enabled: !win.overlayOpen
        onActivated: {
            win.setSidebar(true);
            sidebar.stepChat(1);
        }
    }
    Shortcut {
        sequence: "Alt+Up"
        context: Qt.ApplicationShortcut
        enabled: !win.overlayOpen
        onActivated: {
            win.setSidebar(true);
            sidebar.stepChat(-1);
        }
    }
    Shortcut {
        sequence: "Ctrl+L"
        context: Qt.ApplicationShortcut
        onActivated: {
            win.view = "chat";
            chatPane.focusComposer();
        }
    }
    Shortcut {
        sequences: ["Ctrl+=", "Ctrl++", StandardKey.ZoomIn]
        context: Qt.ApplicationShortcut
        onActivated: Style.grow()
    }
    Shortcut {
        sequences: ["Ctrl+-", StandardKey.ZoomOut]
        context: Qt.ApplicationShortcut
        onActivated: Style.shrink()
    }
    Shortcut {
        sequence: "Ctrl+R"
        context: Qt.ApplicationShortcut
        onActivated: {
            repo.refresh();
            sessions.refresh();
            win.toast(qsTr("Up to date"));
        }
    }
    Shortcut {
        sequence: "Esc"
        context: Qt.ApplicationShortcut
        enabled: !win.overlayOpen
        onActivated: {
            if (win.bigGraph && !win.typing) {
                win.bigGraph = false;
                return;
            }
            // On the board: out of a card's box, back to the card.
            if (win.page === "board") {
                boardPane.leaveBox();
                return;
            }
            if (!win.typing && rightPane.clearGraphSelection())
                return;
            if (win.typing) {
                if (chatPane.activeFocusInside)
                    chatPane.focusList();
                else if (rightPane.activeFocusInside)
                    rightPane.focusList();
                else
                    sidebar.focusList();
                return;
            }
            // Nothing else to close: back to the board.
            win.showBoard();
        }
    }

    // ---- Layout ------------------------------------------------------------

    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
        LayoutMirroring.childrenInherit: true

        RowLayout {
            anchors.fill: parent
            spacing: 0

            SessionSidebar {
                id: sidebar
                Layout.fillHeight: true
                Layout.preferredWidth: win.sidebarOpen ? Style.sidebarWidth : 0
                visible: win.sidebarOpen
                onOpenRequested: (file, cwd) => win.openChat(file, cwd)
                onBoardRequested: win.showBoard()
                onHelpRequested: help.open()
                onSettingsRequested: settingsPopup.open()
            }

            // The chat list's edge: drag it to make the list wider or
            // narrower (remembered); double-click for the default width.
            Rectangle {
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                z: 10
                color: edgeDrag.pressed || edgeDrag.containsMouse ? Style.tint(theme.accent, 0.6) : Style.hairline
                visible: win.sidebarOpen
                MouseArea {
                    id: edgeDrag
                    anchors.fill: parent
                    anchors.leftMargin: -4
                    anchors.rightMargin: -4
                    hoverEnabled: true
                    cursorShape: Qt.SplitHCursor
                    property real startX: 0
                    property int startWidth: 0
                    onPressed: mouse => {
                        startX = mapToItem(null, mouse.x, 0).x;
                        startWidth = Style.sidebarWidth;
                    }
                    onPositionChanged: mouse => {
                        if (!pressed)
                            return;
                        const dx = (mapToItem(null, mouse.x, 0).x - startX) * (LayoutMirroring.enabled ? -1 : 1);
                        Style.settings.sidebarWidth = Math.max(Style.sidebarMinWidth, Math.min(Style.sidebarMaxWidth, Math.round(startWidth + dx)));
                    }
                    onDoubleClicked: Style.settings.sidebarWidth = 0
                    ToolTip.visible: containsMouse && !pressed
                    ToolTip.delay: 800
                    ToolTip.text: qsTr("Drag to resize the chat list. Double-click for the usual width.")
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                // Narrow mode: one big switch between the two views.
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: visible ? switchRow.implicitHeight + 16 : 0
                    visible: win.narrow && win.page === "chat"
                    color: Style.panel

                    RowLayout {
                        id: switchRow
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 8

                        QuietButton {
                            visible: !win.sidebarOpen
                            text: qsTr("Chats")
                            onClicked: win.setSidebar(true)
                        }

                        SegmentedSwitch {
                            Layout.fillWidth: true
                            big: true
                            stretch: true
                            current: win.view
                            options: [
                                { key: "chat", label: qsTr("Chat") },
                                { key: "changes", label: transcript.fileSummary.length > 0
                                      ? qsTr("Work (%1)").arg(transcript.fileSummary.length) : qsTr("Work") }
                            ]
                            onPicked: key => key === "chat" ? win.focusChat() : win.focusChanges()
                        }
                    }
                }

                // Problems from sending or from starting other programs.
                NoticeBanner {
                    Layout.fillWidth: true
                    message: chat.error
                    hint: qsTr("Your message is still in the box, so you can send it again.")
                }
                NoticeBanner {
                    Layout.fillWidth: true
                    message: launcher.error
                }

                BoardPane {
                    id: boardPane
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: win.page === "board"
                    onOpenRequested: (file, cwd) => win.openChat(file, cwd)
                    onNewChatRequested: cwd => win.newChatIn(cwd)
                }

                SplitView {
                    id: split
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: win.page === "chat"
                    orientation: Qt.Horizontal

                    handle: Rectangle {
                        implicitWidth: 7
                        color: SplitHandle.pressed || SplitHandle.hovered ? Style.tint(theme.accent, 0.4) : Style.window
                        Rectangle {
                            anchors.centerIn: parent
                            width: 1
                            height: parent.height
                            color: Style.hairline
                        }
                    }

                    ChatPane {
                        id: chatPane
                        onHelpRequested: help.open()
                        visible: !win.narrow || win.view === "chat"
                        SplitView.fillWidth: true
                        SplitView.minimumWidth: 360
                    }

                    RightPane {
                        id: rightPane
                        visible: !win.narrow || win.view === "changes"
                        SplitView.preferredWidth: win.narrow ? split.width : Math.round(split.width * 0.5)
                        SplitView.minimumWidth: 360
                    }
                }
            }
        }

        // Big view: the graph over everything else, until Esc or G.
        Item {
            id: bigLayerItem
            anchors.fill: parent
            visible: win.bigGraph
            z: 5
        }

        // A short, calm confirmation at the bottom of the window.
        Rectangle {
            id: toastBox
            z: 6
            property bool shown: false
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 120
            width: toastText.implicitWidth + 40
            height: toastText.implicitHeight + 20
            radius: Math.min(8, theme.radius)
            color: Style.raised
            border.color: theme.accent
            border.width: 1
            opacity: shown ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: 180 } }
            Text {
                id: toastText
                anchors.centerIn: parent
                color: Style.text
                font.family: Style.uiFont
                font.pixelSize: Style.base
                font.letterSpacing: Style.letterSpacing
            }
            Timer {
                id: toastTimer
                interval: 2600
                onTriggered: toastBox.shown = false
            }
        }
    }

    Timer {
        id: devStepsTimer
        interval: 1200
        onTriggered: chatPane.openAllRuns()
    }
    Timer {
        id: devTypeTimer
        property string text: ""
        interval: 1200
        onTriggered: chatPane.typeForDemo(text)
    }

    HelpOverlay {
        id: help
    }

    UsagePanel {
        id: usagePanel
    }

    ImageViewer {
        id: imageViewer
    }

    SettingsPopup {
        id: settingsPopup
    }
}
