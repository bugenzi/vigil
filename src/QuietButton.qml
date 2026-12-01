import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// A calm button with a clear label, a big target, and an accent focus ring.
// `primary` fills it with the accent for the one main action on screen.
Button {
    id: control
    property bool primary: false
    property bool danger: false
    property bool compact: false
    property color tone: primary ? theme.accent : Style.button
    // The word's colour; a warning pill sets its own.
    property color labelColor: !enabled ? Style.faint
                             : primary ? theme.accentForeground
                             : danger ? Style.removedBar : Style.text

    Material.roundedScale: theme.radius
    topInset: 0
    bottomInset: 0
    leftInset: 0
    rightInset: 0
    topPadding: 0
    bottomPadding: 0
    leftPadding: compact ? 8 : 12
    rightPadding: compact ? 8 : 12
    implicitHeight: compact ? Style.buttonHeight : Math.max(32, Math.round(Style.base * 2.3))
    implicitWidth: Math.max(implicitHeight, implicitContentWidth + leftPadding + rightPadding)
    // Layouts may not squeeze a button below its word: labels never get cut.
    Layout.minimumWidth: implicitWidth
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus

    contentItem: Text {
        id: label
        text: control.text
        font.family: Style.uiFont
        font.pixelSize: control.compact ? Style.small : Style.base
        font.letterSpacing: Style.letterSpacing
        font.weight: control.primary ? Font.DemiBold : Font.Medium
        color: control.labelColor
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
    background: Rectangle {
        radius: Math.min(6, theme.radius)
        color: !control.enabled ? Style.raised
             : control.primary && control.hovered ? Qt.lighter(theme.accent, 1.12)
             : control.primary ? (control.down ? Qt.darker(theme.accent, 1.15) : theme.accent)
             : control.down ? Style.line
             : control.hovered ? (Qt.colorEqual(control.tone, Style.button) ? Style.buttonHover : Qt.lighter(control.tone, 1.15))
             : control.tone
        border.width: control.visualFocus ? 2 : 0
        border.color: control.primary ? Style.text : theme.accent
        Behavior on color { ColorAnimation { duration: 120 } }
    }
}
