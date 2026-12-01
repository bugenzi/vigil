import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// The open chat, live, with a box to write the next message.
Rectangle {
    id: pane
    color: Style.window

    readonly property bool activeFocusInside: list.activeFocus || composer.activeFocus
    readonly property bool hasChat: transcript.file !== ""
    // Text column width: about 72 characters, so lines stay easy to follow.
    readonly property int columnWidth: Math.min(width - 2 * Style.pad, Math.round(metrics.averageCharacterWidth * 72) + 2 * Style.pad)

    // Unsent text per chat ("" key for a new chat), so switching chats or a
    // failed send never loses what was typed.
    property var drafts: ({})
    property string draftKey: transcript.sessionId
    property string lastSent: ""

    function focusList() { list.forceActiveFocus() }
    function focusComposer() { composer.forceActiveFocus() }

    property string previousKey: ""
    onDraftKeyChanged: {
        // A brand-new chat just got its id: keep whatever is in the box.
        if (previousKey !== "" || drafts[draftKey] !== undefined)
            composer.text = drafts[draftKey] || "";
        previousKey = draftKey;
    }

    function send() {
        const text = composer.text.trim();
        if (!text || chat.running)
            return;
        if (!win.folder) {
            win.toast(qsTr("Pick a chat first, so I know which folder to work in."));
            return;
        }
        lastSent = composer.text;
        composer.text = "";
        stick = true;
        chat.send(transcript.sessionId, win.folder, text);
    }

    Connections {
        target: chat
        function onFinished(ok) {
            // A send that failed puts the message back, unless the user has
            // already started typing something new.
            if (!ok && pane.lastSent && composer.text === "")
                composer.text = pane.lastSent;
            if (ok)
                win.toast(qsTr("Claude is done"));
            pane.lastSent = "";
        }
        function onErrorChanged() {
            if (chat.error && !chat.running && pane.lastSent && composer.text === "") {
                composer.text = pane.lastSent;
                pane.lastSent = "";
            }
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

        // ---- Top bar: what this chat is, and where it runs.
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: topBar.implicitHeight + 20
            color: Style.panel

            RowLayout {
                id: topBar
                anchors.fill: parent
                anchors.leftMargin: Style.pad
                anchors.rightMargin: 10
                spacing: Style.gap

                QuietButton {
                    visible: !win.sidebarOpen && !win.narrow
                    compact: true
                    text: qsTr("Chats")
                    onClicked: win.setSidebar(true)
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Text {
                        id: titleText
                        Layout.fillWidth: true
                        maximumLineCount: 1
                        ToolTip.visible: titleHover.hovered && truncated
                        ToolTip.text: text
                        HoverHandler { id: titleHover }
                        text: pane.hasChat ? (transcript.title || qsTr("Untitled chat")) : qsTr("New chat")
                        elide: Text.ElideRight
                        color: Style.text
                        font.family: Style.uiFont
                        font.pixelSize: Style.title
                        font.weight: Font.DemiBold
                        font.letterSpacing: Style.letterSpacing
                    }
                    PathCrumbs {
                        Layout.fillWidth: true
                        path: win.folder
                        maxParts: 2
                        visible: win.folder !== ""
                        tip: qsTr("%1 — click to open a terminal here").arg(Style.shortPath(win.folder))
                        onSegmentClicked: dir => launcher.openTerminal(dir)
                    }
                }

                QuietButton {
                    compact: true
                    visible: pane.hasChat
                    text: qsTr("Open in terminal")
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("Continue this chat in the Claude Code CLI")
                    onClicked: launcher.resumeInTerminal(transcript.sessionId, transcript.cwd || win.folder, chat.claudePath)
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
                color: Style.line
            }
        }

        // ---- The conversation.
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ListView {
                id: list
                anchors.fill: parent
                clip: true
                model: transcript
                spacing: 0
                activeFocusOnTab: true
                boundsBehavior: Flickable.StopAtBounds
                topMargin: Style.pad
                bottomMargin: Style.pad
                reuseItems: false
                cacheBuffer: 600
                ScrollBar.vertical: ScrollBar {}

                readonly property bool atBottom: contentHeight <= height || contentY + height >= contentHeight + originY - 40

                onMovementEnded: pane.stick = atBottom
                onCountChanged: if (pane.stick) Qt.callLater(list.positionViewAtEnd)
                onContentHeightChanged: if (pane.stick && !moving) Qt.callLater(list.positionViewAtEnd)

                Connections {
                    target: transcript
                    function onLoaded() {
                        pane.stick = true;
                        Qt.callLater(list.positionViewAtEnd);
                    }
                }

                Keys.onPressed: event => {
                    const step = Style.base * 3;
                    if (event.key === Qt.Key_J || event.key === Qt.Key_Down) {
                        list.contentY = Math.min(list.contentY + step, list.contentHeight + list.originY - list.height + list.bottomMargin);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_K || event.key === Qt.Key_Up) {
                        list.contentY = Math.max(list.originY - list.topMargin, list.contentY - step);
                        pane.stick = false;
                        event.accepted = true;
                    } else if (event.key === Qt.Key_G && (event.modifiers & Qt.ShiftModifier)) {
                        pane.stick = true;
                        list.positionViewAtEnd();
                        event.accepted = true;
                    }
                }

                delegate: Item {
                    id: slot
                    required property var model
                    required property int index
                    width: ListView.view.width
                    height: row.height

                    ChatRow {
                        id: row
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

            QuietButton {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 12
                visible: !list.atBottom && list.count > 0
                primary: true
                text: qsTr("Jump to latest")
                onClicked: {
                    pane.stick = true;
                    list.positionViewAtEnd();
                }
            }
        }

        // ---- Composer.
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: composerColumn.implicitHeight + 24
            color: Style.panel
            Rectangle {
                width: parent.width
                height: 1
                color: Style.line
            }

            ColumnLayout {
                id: composerColumn
                width: Math.min(parent.width - 2 * Style.pad, pane.columnWidth)
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                // What Claude is doing right now.
                RowLayout {
                    Layout.fillWidth: true
                    visible: chat.running
                    spacing: 8
                    BusyIndicator {
                        Layout.preferredWidth: Style.base * 1.6
                        Layout.preferredHeight: Style.base * 1.6
                        running: chat.running
                    }
                    BodyText {
                        Layout.fillWidth: true
                        text: chat.status || qsTr("Working…")
                        color: Style.dim
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }
                    QuietButton {
                        compact: true
                        danger: true
                        text: qsTr("Stop")
                        onClicked: chat.stop()
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    ScrollView {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(Math.max(composer.implicitHeight, Style.rowHeight + 8), Style.base * 10)

                        TextArea {
                            id: composer
                            placeholderText: hasChatOrFolder ? qsTr("Write a message to Claude") : qsTr("Pick a chat first")
                            readonly property bool hasChatOrFolder: pane.hasChat || win.folder !== ""
                            enabled: hasChatOrFolder
                            wrapMode: TextEdit.Wrap
                            font.family: Style.uiFont
                            font.pixelSize: Style.base
                            font.letterSpacing: Style.letterSpacing
                            Material.roundedScale: theme.radius
                            Material.containerStyle: Material.Outlined
                            onTextChanged: {
                                const d = pane.drafts;
                                d[pane.draftKey] = text;
                            }
                            Keys.onPressed: event => {
                                if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                        && !(event.modifiers & Qt.ShiftModifier)) {
                                    pane.send();
                                    event.accepted = true;
                                }
                            }
                        }
                    }

                    QuietButton {
                        Layout.alignment: Qt.AlignBottom
                        Layout.bottomMargin: 4
                        primary: true
                        text: qsTr("Send")
                        enabled: !chat.running && composer.text.trim() !== "" && composer.enabled
                        onClicked: pane.send()
                    }
                }

                // Quiet options under the box.
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    OptionPicker {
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
                        label: qsTr("Claude")
                        options: [
                            { value: "acceptEdits", text: qsTr("Can edit files") },
                            { value: "plan", text: qsTr("Plan only") }
                        ]
                        value: chat.permissionMode
                        onPicked: v => chat.permissionMode = v
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        visible: !chat.claudePath
                        text: qsTr("Claude Code is not installed")
                        color: Style.warnText
                        font.family: Style.uiFont
                        font.pixelSize: Style.small
                    }
                }
            }
        }
    }
}
