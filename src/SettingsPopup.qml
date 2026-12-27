import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Reading settings: text size, font, and line wrapping in diffs.
Popup {
    id: popup
    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(parent.width - 48, 460)
    modal: true
    focus: true
    padding: 18
    Material.theme: Material.Dark
    Material.roundedScale: theme.radius
    Overlay.modal: Rectangle { color: "#b0080a0c" }
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    background: Rectangle {
        color: Style.panel
        radius: theme.radius
        border.color: Style.hairline
    }

    contentItem: ColumnLayout {
        spacing: Style.gap

        Text {
            text: qsTr("Reading")
            color: Style.text
            font.family: Style.uiFont
            font.pixelSize: Style.title
            font.weight: Font.Medium
            font.letterSpacing: Style.letterSpacing
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Style.gap
            BodyText {
                Layout.fillWidth: true
                text: qsTr("Text size")
            }
            QuietButton {
                text: qsTr("A−")
                enabled: Style.base > 13
                onClicked: Style.shrink()
            }
            Text {
                Layout.preferredWidth: Style.base * 2.5
                horizontalAlignment: Text.AlignHCenter
                text: Style.base
                color: Style.text
                font.family: Style.uiFont
                font.pixelSize: Style.base
            }
            QuietButton {
                text: qsTr("A+")
                enabled: Style.base < 24
                onClicked: Style.grow()
            }
        }

        BodyText {
            Layout.fillWidth: true
            text: qsTr("Font")
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            QuietButton {
                Layout.fillWidth: true
                text: Style.readingFont
                font.family: Style.readingFont
                primary: !Style.settings.codeFontEverywhere
                onClicked: Style.settings.codeFontEverywhere = false
            }
            QuietButton {
                Layout.fillWidth: true
                text: qsTr("Code font")
                primary: Style.settings.codeFontEverywhere
                onClicked: Style.settings.codeFontEverywhere = true
            }
        }

        CheckBox {
            Layout.fillWidth: true
            text: qsTr("Wrap long lines in changes")
            checked: Style.settings.wrapDiff
            onToggled: Style.settings.wrapDiff = checked
        }

        CheckBox {
            Layout.fillWidth: true
            text: qsTr("Less movement")
            checked: Style.settings.reduceMotion
            onToggled: Style.settings.reduceMotion = checked
        }
        CheckBox {
            Layout.fillWidth: true
            text: qsTr("Less colour: steps, commands and code in greys")
            checked: Style.settings.lessColour
            onToggled: Style.settings.lessColour = checked
        }

        SectionLabel {
            Layout.fillWidth: true
            Layout.topMargin: Style.gap
            text: qsTr("Terminal chats")
        }
        CheckBox {
            Layout.fillWidth: true
            text: qsTr("Let Vigil stop, steer and answer chats in a terminal")
            checked: steering.installed
            onToggled: {
                checked ? steering.install() : steering.uninstall();
                checked = Qt.binding(() => steering.installed);
            }
        }
        BodyText {
            Layout.fillWidth: true
            color: Style.dim
            font.pixelSize: Style.small
            text: steering.error ? steering.error
                  : qsTr("Adds two hooks to ~/.claude/settings.json (a backup is kept): one for Stop and Tell it, one so you can Allow or Deny on the board. Unanswered requests go back to the terminal. Works for chats started after you turn it on. Turn it off to remove both.")
        }

        BodyText {
            Layout.fillWidth: true
            color: Style.dim
            font.pixelSize: Style.small
            text: qsTr("Tip: Ctrl+= and Ctrl+− change the text size anywhere.")
        }

        QuietButton {
            Layout.alignment: Qt.AlignRight
            text: qsTr("Done")
            onClicked: popup.close()
        }
    }
}
