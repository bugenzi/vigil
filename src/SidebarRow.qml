import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// One chat in the chat list, or one of its helper agents under it.
//
//   Title, up to two lines (the whole title on hover or focus)
//   What it does now, while it works ("Editing Checkout.tsx"), changing
//   with a soft crossfade
//   ◆ Needs your OK · just now        ◇ Working · 2 min ago   • • • • •
//   (each dot in its step's kind colour: run, edit, read, …)
//
// Needs you: a bar in the theme's attention colour, a filled diamond and
// the words. Working: an open diamond that breathes, and its last steps as
// dots. Done: quieter. The open chat: a filled background and a bar in the
// accent. "Less movement" stops the breathing and the crossfade.
//
// Rows hold no state that outlives their chat (ListView reuses them), and
// run no timers: the only motion is a few property animations on the rows
// that are on screen.
Rectangle {
    id: row
    required property int index
    required property string kind
    required property string title
    required property string file
    required property string view
    required property string doing
    required property double updatedMs
    required property int depth
    required property string chatId
    required property int agentCount
    required property int agentsLive
    required property string agentModel
    required property int hue
    required property bool folded
    required property int steps
    required property string stepKey
    required property string stepWords
    required property string stepKinds

    // Whether this chat's helper agents are showing (the ▾/▸ mark).
    property bool agentsOpen: false
    signal clicked()
    signal agentsToggled(bool open)

    readonly property bool selected: win.page === "chat" && file === transcript.file
    readonly property bool focused: ListView.isCurrentItem && ListView.view && ListView.view.activeFocus
    readonly property bool needsYou: Style.needsYou(view)
    readonly property bool working: view === "working"
    readonly property bool quiet: !needsYou && !working && !selected
    readonly property bool isAgent: depth > 0
    readonly property bool calm: Style.settings.reduceMotion
    readonly property int indent: Style.listIndent + (isAgent ? 16 : 0)
    // What it does now: while working, or what it waits to do.
    readonly property string nowText: working ? (doing || qsTr("Thinking…"))
                                      : view === "waiting" && doing ? qsTr("Wants to: %1").arg(doing) : ""

    width: ListView.view ? ListView.view.width : 0
    implicitHeight: body.implicitHeight + (isAgent ? 12 : 2 * (Style.gap + 3))
    height: implicitHeight
    color: selected ? Qt.tint(Style.selected, Style.tint(theme.accent, 0.16))
           : hover.hovered ? Style.hover
           : needsYou && !isAgent ? Qt.tint(Style.panel, Style.tint(theme.attention, 0.06))
           : "transparent"
    Behavior on color { enabled: !row.calm; ColorAnimation { duration: Style.fast } }

    // The project's line, from its badge down past its chats.
    Rectangle {
        x: Style.spineX
        width: 2
        height: parent.height
        color: Style.tint(Style.projectTone(row.hue), 0.45)
    }
    // A helper hangs off its chat by a thin line.
    Rectangle {
        visible: row.isAgent
        x: Style.listIndent + 3
        width: 1
        height: parent.height
        color: Style.line
    }
    // The open chat's bar, or the attention bar of a chat that needs you.
    Rectangle {
        visible: row.selected || (row.needsYou && !row.isAgent)
        y: 1
        width: 4
        height: parent.height - 2
        color: row.selected ? theme.accent : theme.attention
    }
    // A hairline between chats, under the words only.
    Rectangle {
        visible: !row.isAgent
        x: row.indent
        anchors.bottom: parent.bottom
        width: parent.width - x - Style.pad
        height: 1
        color: Style.hairline
    }
    // Keyboard focus: a soft outline.
    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        visible: row.focused
        color: "transparent"
        radius: Math.min(4, theme.radius)
        border.width: 1
        border.color: Style.tint(theme.accent, 0.8)
    }

    HoverHandler {
        id: hover
        cursorShape: Qt.PointingHandCursor
    }
    TapHandler {
        onTapped: row.clicked()
    }

    // The whole title, when it doesn't fit, on hover or keyboard focus.
    ToolTip.visible: (hover.hovered || row.focused) && titleLine.truncated
    ToolTip.delay: row.focused && !hover.hovered ? 0 : 500
    ToolTip.text: row.title

    ColumnLayout {
        id: body
        x: row.indent
        width: parent.width - x - Style.pad - 4
        anchors.verticalCenter: parent.verticalCenter
        spacing: 3

        Text {
            id: titleLine
            Layout.fillWidth: true
            text: row.title
            color: row.quiet || row.isAgent && !row.selected ? Style.dim : Style.text
            font.family: Style.uiFont
            font.pixelSize: row.isAgent ? Style.small : Style.base
            font.weight: row.selected || row.needsYou ? Font.DemiBold : row.working ? Font.Medium : Font.Normal
            font.letterSpacing: Style.letterSpacing
            lineHeight: 1.2
            wrapMode: Text.Wrap
            maximumLineCount: row.isAgent ? 1 : 2
            elide: Text.ElideRight
        }

        // What it does now. A new step crossfades in over the old one.
        Item {
            id: nowLine
            Layout.fillWidth: true
            visible: row.nowText !== "" && !row.isAgent
            implicitHeight: nowA.implicitHeight
            property bool showA: true
            function show(text, animate) {
                if (!animate) {
                    nowA.text = text;
                    nowB.text = "";
                    showA = true;
                    return;
                }
                if ((showA ? nowA.text : nowB.text) === text)
                    return;
                if (showA)
                    nowB.text = text;
                else
                    nowA.text = text;
                showA = !showA;
            }
            Text {
                id: nowA
                width: parent.width
                opacity: nowLine.showA ? 1 : 0
                Behavior on opacity { enabled: !row.calm; NumberAnimation { duration: 450; easing.type: Easing.InOutQuad } }
                color: row.view === "waiting" ? theme.attention : Style.text
                elide: Text.ElideRight
                font.family: Style.uiFont
                font.pixelSize: Style.small
                font.letterSpacing: Style.letterSpacing
            }
            Text {
                id: nowB
                width: parent.width
                opacity: nowLine.showA ? 0 : 1
                Behavior on opacity { enabled: !row.calm; NumberAnimation { duration: 450; easing.type: Easing.InOutQuad } }
                color: nowA.color
                elide: Text.ElideRight
                font: nowA.font
            }
        }

        // The state as a mark and a word, then when; the last steps on
        // the right.
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            InkMark {
                visible: row.needsYou
                filled: true
                tone: theme.attention
                size: Math.round(Style.small * 0.55)
            }
            // Working: an open diamond that breathes, slowly.
            InkMark {
                id: workMark
                visible: row.working
                filled: false
                tone: Style.text
                size: Math.round(Style.small * 0.55)
                SequentialAnimation on opacity {
                    running: workMark.visible && !row.calm
                    loops: Animation.Infinite
                    alwaysRunToEnd: true
                    NumberAnimation { to: 0.35; duration: 1100; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 1; duration: 1100; easing.type: Easing.InOutSine }
                }
            }
            Text {
                visible: row.view === "done"
                text: "✓"
                color: Style.faint
                font.pixelSize: Style.small
            }
            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: {
                    if (row.isAgent) {
                        const word = row.view === "idle" ? qsTr("Stopped") : Style.chatStateWord(row.view);
                        return [word, row.agentModel].filter(w => w).join("  ·  ");
                    }
                    const word = Style.chatStateWord(row.view);
                    return (word ? word + "  ·  " : "") + Style.timeAgo(row.updatedMs);
                }
                color: row.needsYou ? theme.attention : row.working ? Style.text : Style.faint
                font.family: Style.uiFont
                font.pixelSize: Style.small
                font.weight: row.needsYou ? Font.DemiBold : Font.Normal
                font.letterSpacing: Style.letterSpacing
            }

            // Its last few steps, one dot each, the newest brightest. A new
            // step's dot grows in.
            Row {
                id: dots
                visible: row.working && row.steps > 0 && !row.isAgent
                spacing: 4
                Layout.alignment: Qt.AlignVCenter
                HoverHandler { id: dotsHover }
                ToolTip.visible: dotsHover.hovered
                ToolTip.delay: 300
                ToolTip.text: qsTr("Last steps:") + "\n" + row.stepWords
                Repeater {
                    model: dots.visible ? row.steps : 0
                    delegate: Rectangle {
                        required property int index
                        readonly property bool newest: index === row.steps - 1
                        width: 6
                        height: 6
                        radius: 3
                        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                        // Each dot in its step's kind colour (grey with
                        // Less colour); older ones fade.
                        color: Style.kindTone(row.stepKinds.split(",")[index] || "other")
                        opacity: 0.35 + 0.65 * (index + 1) / row.steps
                        scale: newest ? row.popScale : 1
                    }
                }
            }
        }

        // "▸ 3 helpers": shows or hides a chat's helper agents.
        Text {
            visible: row.agentCount > 0 && !row.isAgent
            text: (row.agentsOpen ? "▾  " : "▸  ")
                  + (row.agentsLive > 0 ? qsTr("%n helpers working", "", row.agentsLive)
                                        : qsTr("%n helpers", "", row.agentCount))
            color: Style.dim
            font.family: Style.uiFont
            font.pixelSize: Style.small
            font.letterSpacing: Style.letterSpacing
            TapHandler {
                // Before the row's own tap, so this doesn't open the chat.
                grabPermissions: PointerHandler.TakeOverForbidden
                gesturePolicy: TapHandler.ReleaseWithinBounds
                onTapped: row.agentsToggled(!row.agentsOpen)
            }
        }
    }

    // The newest dot grows in when a step lands, unless motion is calm.
    property real popScale: 1
    NumberAnimation {
        id: stepPop
        target: row
        property: "popScale"
        from: 0.2
        to: 1
        duration: 420
        easing.type: Easing.OutBack
    }
    property string lastStepKey: ""
    property string lastChat: ""
    function refreshLive() {
        // A row reused for another chat shows its words at once.
        const same = lastChat === chatId;
        nowLine.show(nowText, same && !calm && visible);
        if (same && stepKey && lastStepKey && stepKey !== lastStepKey && !calm)
            stepPop.restart();
        lastStepKey = stepKey;
        lastChat = chatId;
    }
    onNowTextChanged: refreshLive()
    onStepKeyChanged: refreshLive()
    onChatIdChanged: refreshLive()
    Component.onCompleted: refreshLive()
}
