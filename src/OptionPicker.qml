import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// A small labelled choice ("Model: Default ▾") that opens a menu.
QuietButton {
    id: picker
    property string label: ""
    property var options: []
    property string value: ""
    property string tip: ""
    signal picked(string value)
    readonly property bool menuOpen: menu.visible

    compact: true
    text: {
        for (const o of options)
            if (o.value === value)
                return label + ": " + o.text + "  ▾";
        return label + "  ▾";
    }
    ToolTip.visible: hovered && tip !== "" && !menu.visible
    ToolTip.delay: 500
    ToolTip.text: tip
    onClicked: menu.open()

    Menu {
        id: menu
        y: -height
        Material.roundedScale: theme.radius
        Repeater {
            model: picker.options
            delegate: MenuItem {
                required property var modelData
                text: modelData.text
                checkable: true
                checked: modelData.value === picker.value
                font.family: Style.uiFont
                font.pixelSize: Style.base
                onTriggered: picker.picked(modelData.value)
            }
        }
    }
}
