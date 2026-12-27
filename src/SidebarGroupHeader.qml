import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// A project in the chat list: its monogram badge, its name, and how many
// chats need you or are working, as a shape and a number ("◆ 1  ◇ 2").
// Click, Enter or ←/→ folds it shut or opens it (remembered).
Item {
    id: header
    required property int index
    required property string project
    required property string monogram
    required property int hue
    required property string cwd
    required property int needCount
    required property int workCount
    required property int chatCount
    required property bool collapsed
    signal clicked()

    readonly property bool focused: ListView.isCurrentItem && ListView.view && ListView.view.activeFocus
    // Space above every project but the first, with a hairline in it.
    readonly property int topGap: index === 0 ? 6 : Style.gap * 2 + 4

    width: ListView.view ? ListView.view.width : 0
    height: topGap + Style.rowHeight + 4

    Rectangle {
        visible: header.index > 0
        x: Style.pad
        y: Math.round(header.topGap / 2)
        width: parent.width - 2 * Style.pad
        height: 1
        color: Style.line
    }

    Rectangle {
        id: hit
        y: header.topGap
        width: parent.width
        height: parent.height - header.topGap
        color: hover.hovered ? Style.hover : "transparent"
        Behavior on color { enabled: !Style.settings.reduceMotion; ColorAnimation { duration: Style.fast } }

        // The project's line runs on from under its badge to its chats.
        Rectangle {
            visible: !header.collapsed
            x: Style.spineX
            y: badge.y + badge.height
            width: 2
            height: parent.height - y
            color: Style.tint(badge.tone, 0.45)
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            visible: header.focused
            color: "transparent"
            radius: Math.min(4, theme.radius)
            border.width: 1
            border.color: Style.tint(theme.accent, 0.8)
        }

        ProjectBadge {
            id: badge
            x: Style.pad
            anchors.verticalCenter: parent.verticalCenter
            size: Style.badgeSize
            monogram: header.monogram
            hue: header.hue
        }

        RowLayout {
            x: Style.listIndent
            width: parent.width - x - Style.pad
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            Text {
                Layout.fillWidth: true
                text: header.project
                elide: Text.ElideRight
                color: Style.text
                font.family: Style.uiFont
                font.pixelSize: Style.base
                font.weight: Font.DemiBold
                font.letterSpacing: Style.letterSpacing
            }
            InkMark {
                visible: header.needCount > 0
                filled: true
                tone: theme.attention
                size: Math.round(Style.small * 0.55)
            }
            Text {
                visible: header.needCount > 0
                text: header.needCount
                color: theme.attention
                font.family: Style.uiFont
                font.pixelSize: Style.small
                font.weight: Font.DemiBold
            }
            Text {
                visible: header.needCount > 0 && header.workCount > 0
                text: "·"
                color: Style.faint
                font.pixelSize: Style.small
            }
            InkMark {
                visible: header.workCount > 0
                filled: false
                tone: Style.text
                size: Math.round(Style.small * 0.55)
            }
            Text {
                visible: header.workCount > 0
                text: header.workCount
                color: Style.text
                font.family: Style.uiFont
                font.pixelSize: Style.small
            }
            // Folded shut with nothing going on: how many chats it holds.
            Text {
                visible: header.collapsed && header.needCount + header.workCount === 0
                text: qsTr("%n chats", "", header.chatCount)
                color: Style.faint
                font.family: Style.uiFont
                font.pixelSize: Style.small
            }
            Text {
                text: header.collapsed ? "▸" : "▾"
                color: Style.dim
                font.pixelSize: Style.small
                Layout.leftMargin: 4
            }
        }

        HoverHandler {
            id: hover
            cursorShape: Qt.PointingHandCursor
        }
        TapHandler { onTapped: header.clicked() }
        ToolTip.visible: hover.hovered
        ToolTip.delay: 600
        ToolTip.text: (header.cwd ? Style.shortPath(header.cwd) + "\n" : "")
                      + (header.collapsed ? qsTr("Click to show its chats") : qsTr("Click to fold it shut"))
    }
}
