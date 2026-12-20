import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Several chats at once: pick a project, give each chat its own task, and
// they all start side by side through your own claude. Up to three.
// Keyboard: Tab moves between boxes, Ctrl+Enter starts, Esc closes.
Popup {
    id: fleet
    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(parent.width - 2 * Style.pad, Style.base * 44)
    modal: true
    focus: true
    padding: Style.pad
    Material.theme: Material.Dark
    Overlay.modal: Rectangle { color: "#b0080a0c" }
    closePolicy: Popup.CloseOnEscape
    background: Rectangle {
        color: Style.panel
        radius: theme.radius
        border.color: Style.hairline
    }

    // [{cwd, project}] to pick from.
    property var projects: []
    property string cwd: ""
    readonly property var boxes: [task1, task2, task3]
    readonly property int filled: boxes.filter(b => b.text.trim() !== "").length

    function start(folder) {
        cwd = folder || (projects.length ? projects[0].cwd : "");
        for (const b of boxes)
            b.text = "";
        open();
        task1.forceActiveFocus();
    }
    function go() {
        if (!cwd || filled === 0)
            return;
        const n = chat.startMany(cwd, boxes.map(b => b.text));
        close();
        win.toast(qsTr("Started %n chats. They show on the board.", "", n));
    }

    contentItem: ColumnLayout {
        spacing: Style.gap

        Text {
            Layout.fillWidth: true
            text: qsTr("Start several chats")
            color: Style.text
            font.family: Style.uiFont
            font.pixelSize: Style.title
            font.weight: Font.DemiBold
        }
        BodyText {
            Layout.fillWidth: true
            color: Style.dim
            font.pixelSize: Style.small
            text: qsTr("Each chat gets its own task and works at the same time as the others. Give them different parts of the project, so they don't change the same files.")
        }

        // The project.
        Text {
            text: qsTr("In")
            color: Style.dim
            font.family: Style.uiFont
            font.pixelSize: Style.small
        }
        Flow {
            Layout.fillWidth: true
            spacing: Style.gap
            Repeater {
                model: {
                    const list = fleet.projects.slice();
                    if (fleet.cwd && !list.some(p => p.cwd === fleet.cwd))
                        list.unshift({ cwd: fleet.cwd, project: Style.fileName(fleet.cwd) });
                    return list;
                }
                delegate: QuietButton {
                    required property var modelData
                    primary: modelData.cwd === fleet.cwd
                    text: (modelData.cwd === fleet.cwd ? "● " : "") + modelData.project
                    ToolTip.visible: hovered
                    ToolTip.text: Style.shortPath(modelData.cwd)
                    onClicked: fleet.cwd = modelData.cwd
                }
            }
        }

        component TaskBox: TextArea {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.max(Style.rowHeight * 1.6, implicitHeight)
            wrapMode: TextEdit.Wrap
            font.family: Style.uiFont
            font.pixelSize: Style.base
            KeyNavigation.priority: KeyNavigation.BeforeItem
            Keys.onPressed: event => {
                if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && (event.modifiers & Qt.ControlModifier)) {
                    fleet.go();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Tab) {
                    nextItemInFocusChain(!(event.modifiers & Qt.ShiftModifier)).forceActiveFocus();
                    event.accepted = true;
                }
            }
        }
        TaskBox { id: task1; placeholderText: qsTr("Chat 1: what should it do?") }
        TaskBox { id: task2; placeholderText: qsTr("Chat 2 (optional)") }
        TaskBox { id: task3; placeholderText: qsTr("Chat 3 (optional)") }

        RowLayout {
            Layout.fillWidth: true
            spacing: Style.gap
            Text {
                Layout.fillWidth: true
                text: qsTr("Tab next box  ·  Ctrl+Enter start  ·  Esc close")
                color: Style.faint
                font.family: Style.uiFont
                font.pixelSize: Style.small
            }
            QuietButton {
                text: qsTr("Cancel")
                onClicked: fleet.close()
            }
            QuietButton {
                primary: true
                enabled: fleet.filled > 0 && fleet.cwd !== ""
                text: fleet.filled > 1 ? qsTr("Start %1 chats").arg(fleet.filled) : qsTr("Start")
                onClicked: fleet.go()
            }
        }
    }
}
