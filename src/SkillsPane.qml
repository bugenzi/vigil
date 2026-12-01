import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Skills: the ones this chat used, then every skill Claude can use here,
// grouped by where it comes from. Skills you or this project wrote are
// tinted, and always say so in words too. A used skill jumps to its place
// in the chat; any skill opens its SKILL.md in the editor.
Rectangle {
    id: pane
    color: Style.window

    readonly property bool activeFocusInside: list.activeFocus
    function focusList() { list.forceActiveFocus() }

    readonly property var used: transcript.skillsUsed
    // Names used in this chat, for the "used" mark in the full list.
    readonly property var usedNames: {
        const out = {};
        for (const u of used) {
            const s = win.skillInfo(u.name);
            if (s)
                out[s.name] = u;
        }
        return out;
    }
    // Only real skills count as used; /model and friends are not skills.
    readonly property var usedSkills: used.filter(u => win.skillInfo(u.name) !== null)

    function groupTitle(source) {
        switch (source) {
        case "project": return qsTr("This project's skills");
        case "yours": return qsTr("Your skills");
        case "anthropic": return qsTr("From Anthropic");
        case "plugin": return qsTr("From plugins");
        }
        return source;
    }

    // One flat list: headers, used skills, then all skills by group.
    readonly property var rows: {
        const out = [];
        if (usedSkills.length > 0) {
            out.push({ type: "header", title: qsTr("Used in this chat") });
            for (const u of usedSkills)
                out.push({ type: "used", use: u, skill: win.skillInfo(u.name) });
        }
        let group = "";
        for (const s of win.skills) {
            if (s.source !== group) {
                group = s.source;
                out.push({ type: "header", title: groupTitle(group) });
            }
            out.push({ type: "skill", skill: s });
        }
        return out;
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        Text {
            Layout.fillWidth: true
            Layout.margins: Style.pad
            Layout.bottomMargin: 4
            text: win.skills.length === 0
                  ? qsTr("No skills found. Skills live in ~/.claude/skills and in a project's .claude/skills.")
                  : qsTr("Skills Claude can use here. Tinted ones are yours.")
            wrapMode: Text.Wrap
            color: Style.dim
            font.family: Style.uiFont
            font.pixelSize: Style.small
            font.letterSpacing: Style.letterSpacing
        }

        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: pane.rows
            boundsBehavior: Flickable.StopAtBounds
            maximumFlickVelocity: Style.maxFlickVelocity
            flickDeceleration: Style.flickDeceleration
            ScrollBar.vertical: ScrollBar { width: Style.scrollBarWidth }
            keyNavigationEnabled: true

            delegate: Loader {
                required property var modelData
                required property int index
                width: ListView.view.width
                sourceComponent: modelData.type === "header" ? header : skillRow
            }
        }
    }

    Component {
        id: header
        Text {
            topPadding: Style.pad
            bottomPadding: 6
            leftPadding: Style.pad
            text: parent ? parent.modelData.title : ""
            color: Style.faint
            font.family: Style.uiFont
            font.pixelSize: Style.small
            font.weight: Font.Medium
            font.letterSpacing: Style.letterSpacing
        }
    }

    Component {
        id: skillRow
        Item {
            id: rowItem
            readonly property var entry: parent ? parent.modelData : ({})
            readonly property bool isUse: entry.type === "used"
            readonly property var skill: entry.skill || ({})
            readonly property var use: isUse ? entry.use : pane.usedNames[skill.name]
            readonly property bool custom: !!skill.custom
            implicitHeight: card.implicitHeight + 6

            Rectangle {
                id: card
                x: Style.pad
                width: parent.width - 2 * Style.pad
                implicitHeight: body.implicitHeight + 16
                radius: Style.radius
                color: mouse.containsMouse ? Style.hover
                     : rowItem.custom ? Style.skillBg : Style.panel
                border.color: rowItem.custom ? Style.tint(Style.skillTone, 0.45) : Style.line

                ColumnLayout {
                    id: body
                    x: 12
                    y: 8
                    width: parent.width - 24
                    spacing: 3

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Text {
                            Layout.fillWidth: true
                            text: rowItem.skill.name || ""
                            elide: Text.ElideRight
                            color: Style.text
                            font.family: Style.uiFont
                            font.pixelSize: Style.base
                            font.weight: Font.Medium
                        }
                        TagLabel {
                            visible: rowItem.custom
                            text: rowItem.skill.source === "project" ? qsTr("this project's") : qsTr("yours")
                            tone: Style.skillTone
                            filled: true
                        }
                        TagLabel {
                            visible: !rowItem.isUse && !!rowItem.use
                            text: qsTr("used")
                            tone: Style.skillTone
                        }
                    }
                    // Who used it and how often, for skills used in this chat.
                    Text {
                        visible: rowItem.isUse
                        Layout.fillWidth: true
                        text: !rowItem.use ? ""
                              : (rowItem.use.byYou ? qsTr("You asked for it") : qsTr("Claude chose it"))
                                + (rowItem.use.count > 1 ? " · " + qsTr("%1 times").arg(rowItem.use.count) : "")
                        color: Style.skillTone
                        font.family: Style.uiFont
                        font.pixelSize: Style.small
                        font.letterSpacing: Style.letterSpacing
                    }
                    Text {
                        visible: text !== ""
                        Layout.fillWidth: true
                        text: rowItem.skill.hint || ""
                        wrapMode: Text.Wrap
                        maximumLineCount: rowItem.isUse ? 1 : 2
                        elide: Text.ElideRight
                        color: Style.dim
                        font.family: Style.uiFont
                        font.pixelSize: Style.small
                        font.letterSpacing: Style.letterSpacing
                        lineHeight: 1.25
                    }
                }

                MouseArea {
                    id: mouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (rowItem.isUse)
                            win.showChatRow(rowItem.use.row);
                        else if (rowItem.skill.file)
                            launcher.openInEditor(rowItem.skill.file, 0);
                    }
                    ToolTip.visible: containsMouse
                    ToolTip.delay: 500
                    ToolTip.text: rowItem.isUse ? qsTr("Show where it was used in the chat")
                                                : qsTr("Open %1 in the editor").arg(Style.shortPath(rowItem.skill.file || ""))
                }
            }
        }
    }
}
