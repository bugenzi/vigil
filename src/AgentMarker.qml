import QtQuick
import QtQuick.Layouts

// A chat on the map: its number, its state as a shape (a turning ring
// while working, a filled diamond when it needs your OK) and its name. It
// glides to the file the chat is on; with Less movement it jumps there.
Rectangle {
    id: marker
    // {number, state, name, path}
    property var agent: ({})
    // {x, y, width}: the file's row on the map (pointOf), or null.
    property var point: null
    property int offset: 0
    property bool calm: false
    property bool spinning: true

    readonly property bool waiting: agent.state === "waiting"
    visible: !!point
    z: 10
    height: Math.round(Style.small * 1.75)
    width: Math.min(row.implicitWidth + 14, Math.max(60, (point ? point.width : 200) * 0.5))
    radius: height / 2
    color: waiting ? Qt.tint(Style.window, Style.tint(theme.attention, 0.25)) : Style.raised
    border.width: 2
    border.color: waiting ? theme.attention : theme.accent
    x: point ? point.x + point.width - width - offset : 0
    // Stacked markers shift left only, so each stays on its file's row.
    y: point ? point.y - height / 2 : 0

    Behavior on x {
        enabled: !marker.calm
        NumberAnimation { duration: 600; easing.type: Easing.InOutCubic }
    }
    Behavior on y {
        enabled: !marker.calm
        NumberAnimation { duration: 600; easing.type: Easing.InOutCubic }
    }

    RowLayout {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        x: 7
        width: marker.width - 14
        spacing: 5
        InkSpinner {
            visible: !marker.waiting
            running: visible && marker.spinning && !marker.calm
            size: Math.round(Style.small * 0.95)
            color: Style.text
        }
        InkMark {
            visible: marker.waiting
            filled: true
            tone: theme.attention
            size: Math.round(Style.small * 0.75)
        }
        Text {
            text: marker.agent.number !== undefined ? String(marker.agent.number) : ""
            color: Style.text
            font.family: Style.uiFont
            font.pixelSize: Style.small
            font.weight: Font.Bold
        }
        Text {
            Layout.fillWidth: true
            text: marker.agent.name || ""
            elide: Text.ElideRight
            color: Style.text
            font.family: Style.uiFont
            font.pixelSize: Style.small
        }
    }
}
