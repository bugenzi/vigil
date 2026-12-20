import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// One picture, large, over the window. ← → flip through all the pictures
// in the chat, o opens it in the system's picture viewer, Esc closes.
Popup {
    id: viewer
    parent: Overlay.overlay
    x: 0
    y: 0
    width: parent ? parent.width : 0
    height: parent ? parent.height : 0
    modal: true
    focus: true
    padding: Style.pad
    Material.theme: Material.Dark
    Overlay.modal: Rectangle { color: "#f4080a0c" }
    closePolicy: Popup.CloseOnEscape
    background: Item {}

    property var paths: []
    property int at: 0
    readonly property string path: paths.length ? paths[Math.max(0, Math.min(at, paths.length - 1))] : ""

    // Shows `path`, with `list` (every picture in the chat) to flip through.
    function show(path, list) {
        paths = list && list.indexOf(path) >= 0 ? list : [path];
        at = paths.indexOf(path);
        open();
    }
    function flip(step) {
        if (paths.length > 1)
            at = (at + step + paths.length) % paths.length;
    }

    enter: Transition {
        enabled: !Style.settings.reduceMotion
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 140 }
    }

    contentItem: Item {
        focus: true
        Keys.onPressed: event => {
            switch (event.key) {
            case Qt.Key_Left:
            case Qt.Key_H:
            case Qt.Key_K: viewer.flip(-1); break;
            case Qt.Key_Right:
            case Qt.Key_L:
            case Qt.Key_J:
            case Qt.Key_Space: viewer.flip(1); break;
            case Qt.Key_O: Qt.openUrlExternally(Style.fileUrl(viewer.path)); break;
            default: return;
            }
            event.accepted = true;
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: Style.gap

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Image {
                    id: big
                    anchors.fill: parent
                    source: Style.fileUrl(viewer.path)
                    asynchronous: true
                    // Never decoded bigger than the screen needs.
                    sourceSize.width: Math.round(width * Screen.devicePixelRatio)
                    sourceSize.height: Math.round(height * Screen.devicePixelRatio)
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                }
                Text {
                    anchors.centerIn: parent
                    visible: big.status !== Image.Ready
                    text: big.status === Image.Error ? qsTr("Can't show this picture") : qsTr("Loading…")
                    color: Style.dim
                    font.family: Style.uiFont
                    font.pixelSize: Style.base
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: viewer.close()
                }
            }

            // Where it is, and the keys, in words.
            RowLayout {
                Layout.fillWidth: true
                spacing: Style.gap
                Text {
                    visible: viewer.paths.length > 1
                    text: qsTr("%1 of %2").arg(viewer.at + 1).arg(viewer.paths.length)
                    color: Style.text
                    font.family: Style.uiFont
                    font.pixelSize: Style.base
                }
                Text {
                    Layout.fillWidth: true
                    text: Style.shortPath(viewer.path)
                    elide: Text.ElideMiddle
                    color: Style.dim
                    font.family: Style.codeFont
                    font.pixelSize: Style.small
                }
                QuietButton {
                    visible: viewer.paths.length > 1
                    compact: true
                    text: qsTr("← Back")
                    onClicked: viewer.flip(-1)
                }
                QuietButton {
                    visible: viewer.paths.length > 1
                    compact: true
                    text: qsTr("Next →")
                    onClicked: viewer.flip(1)
                }
                QuietButton {
                    compact: true
                    text: qsTr("Open (o)")
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("Open in your picture viewer")
                    onClicked: Qt.openUrlExternally(Style.fileUrl(viewer.path))
                }
                QuietButton {
                    compact: true
                    text: qsTr("Close (Esc)")
                    onClicked: viewer.close()
                }
            }
        }
    }
}
