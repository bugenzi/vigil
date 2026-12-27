import QtQuick
import QtQuick.Controls

// An id (a task, an agent, a commit) as a short, quiet chip: its first 7
// characters in the code font. Hover shows it whole; a click copies it.
Rectangle {
    id: chip
    property string value: ""
    implicitWidth: label.implicitWidth + 12
    implicitHeight: label.implicitHeight + 4
    radius: Math.min(4, theme.radius)
    color: hover.hovered ? Style.buttonHover : Style.button
    border.width: 1
    border.color: Style.hairline

    Text {
        id: label
        anchors.centerIn: parent
        // Prefixed ids ("toolu_01Ab…") keep their prefix and 7 more.
        text: {
            const cut = chip.value.indexOf("_") > 0 ? chip.value.indexOf("_") + 1 : 0;
            return chip.value.length > cut + 7 ? chip.value.slice(0, cut + 7) : chip.value;
        }
        color: Style.dim
        font.family: Style.codeFont
        font.pixelSize: Math.max(11, Style.small - 1)
    }
    HoverHandler {
        id: hover
        cursorShape: Qt.PointingHandCursor
    }
    TapHandler {
        onTapped: {
            launcher.copy(chip.value);
            win.toast(qsTr("Copied %1").arg(chip.value));
        }
    }
    ToolTip.visible: hover.hovered
    ToolTip.delay: 300
    ToolTip.text: chip.value + "\n" + qsTr("Click to copy")
}
