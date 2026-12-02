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
                             : danger ? Style.removedBar
                             : hovered || visualFocus ? Style.text : Style.dim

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
        Behavior on color { ColorAnimation { duration: Style.fast } }
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
    // Plain buttons are just their word, like ink on the page: no surface
    // and no outline until the pointer comes near, then a 1 px hairline.
    // Only `primary` is a solid shape, so the one main action stands out.
    background: Rectangle {
        readonly property bool plain: !control.primary && Qt.colorEqual(control.tone, Style.button)
        radius: Style.radiusSmall
        color: !control.enabled ? "transparent"
             : control.primary && control.hovered ? Qt.lighter(theme.accent, 1.1)
             : control.primary ? (control.down ? Qt.darker(theme.accent, 1.15) : theme.accent)
             : control.down ? Style.hover
             : !plain ? (control.hovered ? Qt.lighter(control.tone, 1.15) : control.tone)
             : "transparent"
        border.width: control.visualFocus ? 2 : (plain && control.hovered && control.enabled ? 1 : 0)
        border.color: control.visualFocus ? (control.primary ? Style.text : theme.accent) : Style.line
        Behavior on color { ColorAnimation { duration: Style.fast } }
    }
}
