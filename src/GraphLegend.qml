import QtQuick
import QtQuick.Controls

// What the graph's shapes, lines and colours mean, always in words. Hovering
// a folder lights its files in the graph.
Rectangle {
    id: legend
    property bool open: true
    property var groups: []
    property var colorFor: g => Style.groupNeutral
    property var nameFor: g => g
    property real maxWidth: 400
    signal openToggled()
    signal groupHovered(var group)

    // A fixed width lets the entries flow into a few short lines.
    width: Math.min(maxWidth, open ? Math.round(Style.base * 26) : head.implicitWidth + 2 * Style.pad)
    height: col.implicitHeight + 2 * Style.gap
    radius: Style.radius
    color: Style.tint(Style.panel, 0.92)
    border.color: Style.hairline
    Behavior on height { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    clip: true

    // Clicks on the legend stay on the legend, not the graph below it.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
    }

    // One mark drawn in QML so it matches the canvas exactly.
    component Mark: Item {
        property string shape: "dot"
        property color tone: Style.groupNeutral
        width: 22
        height: 14
        Rectangle {
            visible: parent.shape === "square"
            anchors.centerIn: parent
            width: 11
            height: 11
            radius: 2
            color: theme.accent
        }
        Rectangle {
            visible: parent.shape === "dot" || parent.shape === "ring"
            anchors.centerIn: parent
            width: 9
            height: 9
            radius: 4.5
            color: parent.tone
        }
        Rectangle {
            visible: parent.shape === "ring"
            anchors.centerIn: parent
            width: 15
            height: 15
            radius: 7.5
            color: "transparent"
            border.width: 1.4
            border.color: Style.tint(Style.text, 0.75)
        }
        Rectangle {
            visible: parent.shape === "edit" || parent.shape === "create"
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: parent.shape === "create" ? 3 : 1.5
            radius: 1
            color: Style.graphLink
        }
        Row {
            visible: parent.shape === "read"
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3
            Repeater {
                model: 4
                Rectangle { width: 3; height: 1.2; color: Style.graphLink }
            }
        }
    }

    component Entry: Row {
        property alias shape: mark.shape
        property alias tone: mark.tone
        property alias text: word.text
        spacing: 6
        height: Math.max(18, word.implicitHeight)
        Mark {
            id: mark
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            id: word
            anchors.verticalCenter: parent.verticalCenter
            color: Style.dim
            font.family: Style.uiFont
            font.pixelSize: Style.small
            font.letterSpacing: Style.letterSpacing
        }
    }

    Column {
        id: col
        x: Style.pad
        y: Style.gap
        width: legend.width - 2 * Style.pad
        spacing: Style.gap

        Row {
            id: head
            spacing: Style.gap
            Text {
                text: qsTr("Legend")
                color: Style.text
                font.family: Style.uiFont
                font.pixelSize: Style.small
                font.weight: Font.Medium
                font.letterSpacing: Style.letterSpacing
            }
            Text {
                text: legend.open ? qsTr("Hide") : qsTr("Show")
                color: headMouse.containsMouse ? Style.text : Style.faint
                font.family: Style.uiFont
                font.pixelSize: Style.small
                font.letterSpacing: Style.letterSpacing
                Behavior on color { ColorAnimation { duration: 140 } }
            }
        }

        Flow {
            id: body
            visible: legend.open
            width: col.width
            spacing: Style.gap
            Entry { shape: "square"; text: qsTr("Your prompt") }
            Entry { shape: "dot"; text: qsTr("File") }
            Entry { shape: "ring"; text: qsTr("Changed file, bright until committed") }
            Entry { shape: "read"; text: qsTr("Read") }
            Entry { shape: "edit"; text: qsTr("Edited") }
            Entry { shape: "create"; text: qsTr("Created") }
        }

        Flow {
            visible: legend.open && legend.groups.length > 0
            width: col.width
            spacing: Style.gap
            Text {
                height: 18
                verticalAlignment: Text.AlignVCenter
                text: qsTr("Folders:")
                color: Style.faint
                font.family: Style.uiFont
                font.pixelSize: Style.small
                font.letterSpacing: Style.letterSpacing
            }
            Repeater {
                model: legend.groups
                delegate: Entry {
                    required property var modelData
                    shape: "dot"
                    tone: legend.colorFor(modelData)
                    text: legend.nameFor(modelData)
                    opacity: groupHover.hovered ? 1 : 0.92
                    HoverHandler {
                        id: groupHover
                        onHoveredChanged: legend.groupHovered(hovered ? modelData : null)
                    }
                }
            }
        }
    }

    MouseArea {
        id: headMouse
        x: 0
        y: 0
        width: legend.width
        height: head.height + Style.gap + 2
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: legend.openToggled()
    }
}
