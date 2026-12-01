import QtQuick
import QtQuick.Layouts

// A gentle, dismissible strip for something that went wrong. It hides until
// the message changes again once dismissed.
Rectangle {
    id: banner
    property string message: ""
    property string hint: ""
    property string dismissed: ""
    readonly property bool shown: message !== "" && message !== dismissed

    visible: shown
    implicitHeight: shown ? row.implicitHeight + 16 : 0
    color: Style.errorBg

    Rectangle {
        width: 4
        height: parent.height
        color: Style.warnText
    }

    RowLayout {
        id: row
        anchors.fill: parent
        anchors.leftMargin: Style.pad
        anchors.rightMargin: 8
        anchors.topMargin: 8
        anchors.bottomMargin: 8
        spacing: Style.gap

        BodyText {
            Layout.fillWidth: true
            text: banner.hint ? banner.message + "  " + banner.hint : banner.message
        }
        QuietButton {
            compact: true
            text: qsTr("OK")
            onClicked: banner.dismissed = banner.message
        }
    }
}
