import QtQuick
import QtQuick.Controls

// Pictures in a row, as thumbnails. Each loads in the background at
// thumbnail size, so big chats stay fast. The file's name sits small under
// it. Click one to see it large (opened).
Flow {
    id: strip
    // Absolute paths (already checked by Images::usable).
    property var paths: []
    property int thumbHeight: Math.round(Style.base * 9)
    property int thumbMaxWidth: Math.round(Style.base * 16)
    property bool showNames: true
    signal opened(string path)

    visible: paths && paths.length > 0
    spacing: Style.gap

    Repeater {
        model: strip.paths
        delegate: Column {
            id: thumb
            required property string modelData
            spacing: 2
            width: strip.showNames ? Math.max(frame.width, Math.min(nameText.implicitWidth, strip.thumbMaxWidth)) : frame.width

            Rectangle {
                id: frame
                width: picture.status === Image.Ready
                       ? Math.min(strip.thumbMaxWidth, Math.max(Style.base * 3, Math.round(picture.implicitWidth * strip.thumbHeight / Math.max(1, picture.implicitHeight))))
                       : strip.thumbHeight
                height: strip.thumbHeight
                radius: Style.radius
                color: Style.hover
                border.width: hover.hovered ? 2 : 1
                border.color: hover.hovered ? theme.accent : Style.line
                clip: true

                Image {
                    id: picture
                    anchors.fill: parent
                    anchors.margins: 1
                    source: Style.fileUrl(thumb.modelData)
                    asynchronous: true
                    cache: true
                    // Decoded at thumbnail size, never full size.
                    sourceSize.height: strip.thumbHeight * 2
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    opacity: status === Image.Ready ? 1 : 0
                    Behavior on opacity {
                        enabled: !Style.settings.reduceMotion
                        NumberAnimation { duration: 180 }
                    }
                }
                Text {
                    anchors.centerIn: parent
                    width: parent.width - 8
                    visible: picture.status !== Image.Ready
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: picture.status === Image.Error ? qsTr("Can't show this picture") : qsTr("Loading…")
                    color: Style.dim
                    font.family: Style.uiFont
                    font.pixelSize: Style.small
                }
                HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: strip.opened(thumb.modelData) }
                ToolTip.visible: hover.hovered
                ToolTip.text: qsTr("See it large") + "\n" + Style.shortPath(thumb.modelData)
            }
            Text {
                id: nameText
                visible: strip.showNames
                width: parent.width
                text: Style.fileName(thumb.modelData)
                elide: Text.ElideMiddle
                color: Style.dim
                font.family: Style.codeFont
                font.pixelSize: Style.small
            }
        }
    }
}
