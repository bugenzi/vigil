import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// A calm button with a clear label, a big target, and an accent focus ring.
// `primary` fills it with the accent for the one main action on screen.
Button {
    id: control
    property bool primary: false
    property bool danger: false
    property bool compact: false
    property color tone: primary ? theme.accent : Style.button

    Material.roundedScale: theme.radius
    topInset: 0
    bottomInset: 0
    leftInset: 0
    rightInset: 0
    topPadding: 0
    bottomPadding: 0
    leftPadding: compact ? 10 : 16
    rightPadding: compact ? 10 : 16
    implicitHeight: compact ? Math.max(32, Math.round(Style.base * 2)) : Math.max(36, Math.round(Style.base * 2.4))
    implicitWidth: Math.max(implicitHeight, implicitContentWidth + leftPadding + rightPadding)
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus

    contentItem: Text {
        id: label
        text: control.text
        font.family: Style.uiFont
        font.pixelSize: control.compact ? Style.small : Style.base
        font.letterSpacing: Style.letterSpacing
        font.weight: control.primary ? Font.DemiBold : Font.Medium
        color: !control.enabled ? Style.faint
             : control.primary ? theme.accentForeground
             : control.danger ? Style.removedBar : Style.text
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
    background: Rectangle {
        radius: Math.min(6, theme.radius)
        color: !control.enabled ? Style.raised
             : control.primary && control.hovered ? Qt.lighter(theme.accent, 1.12)
             : control.primary ? (control.down ? Qt.darker(theme.accent, 1.15) : theme.accent)
             : control.down ? Style.line : control.hovered ? Style.buttonHover : control.tone
        border.width: control.visualFocus ? 2 : 0
        border.color: control.primary ? Style.text : theme.accent
        Behavior on color { ColorAnimation { duration: 120 } }
    }
}
