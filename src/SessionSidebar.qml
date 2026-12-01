import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// The list of Claude Code chats, grouped by project, newest project first.
Rectangle {
    id: sidebar
    color: Style.panel

    signal openRequested(string file, string cwd)
    signal helpRequested()
    signal settingsRequested()

    readonly property bool activeFocusInside: list.activeFocus || search.activeFocus

    function focusList() { list.forceActiveFocus() }
    function focusSearch() {
        search.forceActiveFocus();
        search.selectAll();
    }

    // Groups the chats by project (projects ordered by their newest chat),
    // keeping newest first inside each, and filters by the search words.
    function rows() {
        const words = search.text.trim().toLowerCase().split(/\s+/).filter(w => w.length);
        const groups = [];
        const byProject = {};
        for (const s of sessions.sessions) {
            const hay = (s.title + " " + s.project).toLowerCase();
            if (words.some(w => hay.indexOf(w) < 0))
                continue;
            const key = s.project || qsTr("Other");
            if (!byProject[key]) {
                byProject[key] = [];
                groups.push(key);
            }
            byProject[key].push(s);
        }
        const out = [];
        for (const g of groups)
            for (const s of byProject[g])
                out.push({ id: s.id, file: s.file, cwd: s.cwd, project: g, title: s.title,
                           updatedMs: s.updatedMs, live: s.live });
        return out;
    }

    // Updates rows in place when the order is unchanged, so a live chat
    // ticking along doesn't make the list jump.
    function sync() {
        const next = rows();
        let same = next.length === model.count;
        for (let i = 0; same && i < next.length; ++i)
            same = model.get(i).id === next[i].id;
        if (same) {
            for (let i = 0; i < next.length; ++i)
                model.set(i, next[i]);
            return;
        }
        const y = list.contentY;
        model.clear();
        for (const r of next)
            model.append(r);
        list.contentY = y;
        list.currentIndex = indexOfFile(transcript.file);
    }

    function indexOfFile(file) {
        for (let i = 0; i < model.count; ++i)
            if (model.get(i).file === file)
                return i;
        return -1;
    }

    function openAt(i) {
        if (i < 0 || i >= model.count)
            return;
        list.currentIndex = i;
        const r = model.get(i);
        openRequested(r.file, r.cwd);
    }

    ListModel { id: model }

    Connections {
        target: sessions
        function onChanged() { sidebar.sync() }
    }
    Connections {
        target: transcript
        function onLoaded() { list.currentIndex = sidebar.indexOfFile(transcript.file) }
    }
    Component.onCompleted: sync()

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Style.pad
            Layout.rightMargin: 8
            Layout.topMargin: 10
            spacing: 4

            Text {
                Layout.fillWidth: true
                text: qsTr("Chats")
                color: Style.text
                font.family: Style.uiFont
                font.pixelSize: Style.title
                font.weight: Font.DemiBold
                font.letterSpacing: Style.letterSpacing
            }
            QuietButton {
                compact: true
                text: "Aa"
                ToolTip.visible: hovered
                ToolTip.text: qsTr("Text size and font")
                onClicked: sidebar.settingsRequested()
            }
            QuietButton {
                compact: true
                text: "?"
                ToolTip.visible: hovered
                ToolTip.text: qsTr("Keyboard shortcuts")
                onClicked: sidebar.helpRequested()
            }
        }

        TextField {
            id: search
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.topMargin: 6
            Layout.bottomMargin: 6
            placeholderText: qsTr("Search chats")
            font.family: Style.uiFont
            font.pixelSize: Style.base
            Material.roundedScale: theme.radius
            Material.containerStyle: Material.Outlined
            onTextChanged: sidebar.sync()
            Keys.onDownPressed: list.forceActiveFocus()
            Keys.onReturnPressed: {
                sidebar.openAt(0);
                list.forceActiveFocus();
            }
        }

        BodyText {
            Layout.fillWidth: true
            Layout.margins: Style.pad
            visible: sessions.error !== ""
            color: Style.warnText
            text: sessions.error
        }

        BodyText {
            Layout.fillWidth: true
            Layout.margins: Style.pad
            visible: model.count === 0 && sessions.error === ""
            color: Style.dim
            text: search.text.trim()
                  ? qsTr("No chats match “%1”.").arg(search.text.trim())
                  : qsTr("No Claude Code chats yet. Start one in a terminal with `claude`.")
        }

        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: model
            currentIndex: -1
            boundsBehavior: Flickable.StopAtBounds
            keyNavigationEnabled: false
            highlightMoveDuration: 0
            ScrollBar.vertical: ScrollBar {}
            activeFocusOnTab: true

            Keys.onPressed: event => {
                if (event.key === Qt.Key_J || event.key === Qt.Key_Down) {
                    sidebar.openAt(Math.min(model.count - 1, currentIndex + 1));
                    event.accepted = true;
                } else if (event.key === Qt.Key_K || event.key === Qt.Key_Up) {
                    sidebar.openAt(Math.max(0, currentIndex - 1));
                    event.accepted = true;
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    sidebar.openAt(currentIndex);
                    event.accepted = true;
                }
            }

            section.property: "project"
            section.delegate: Item {
                required property string section
                width: ListView.view.width
                height: sectionText.implicitHeight + 20
                Text {
                    id: sectionText
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: Style.pad
                    anchors.bottomMargin: 4
                    text: parent.section
                    elide: Text.ElideRight
                    color: Style.dim
                    font.family: Style.uiFont
                    font.pixelSize: Style.small
                    font.weight: Font.DemiBold
                    font.letterSpacing: Style.letterSpacing
                }
            }

            delegate: Rectangle {
                id: row
                required property int index
                required property string title
                required property string file
                required property string cwd
                required property double updatedMs
                required property bool live
                readonly property bool selected: file === transcript.file

                width: ListView.view.width
                height: Math.max(Style.rowHeight, body.implicitHeight + 16)
                color: selected ? Style.selected : rowMouse.containsMouse ? Style.hover : "transparent"
                Behavior on color { ColorAnimation { duration: 120 } }

                Rectangle {
                    width: 4
                    height: parent.height
                    color: theme.accent
                    visible: row.selected
                }
                Rectangle {
                    anchors.fill: parent
                    color: "transparent"
                    border.width: 2
                    border.color: theme.accent
                    radius: Math.min(4, theme.radius)
                    visible: list.activeFocus && list.currentIndex === row.index
                }

                Column {
                    id: body
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: Style.pad
                    anchors.rightMargin: 12
                    spacing: 2

                    Text {
                        width: parent.width
                        text: row.title
                        color: Style.text
                        font.family: Style.uiFont
                        font.pixelSize: Style.base
                        font.weight: row.selected ? Font.DemiBold : Font.Normal
                        font.letterSpacing: Style.letterSpacing
                        lineHeight: 1.3
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    Row {
                        spacing: 6
                        Rectangle {
                            visible: row.live
                            width: 8
                            height: 8
                            radius: 4
                            color: Style.addedBar
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Text {
                            text: row.live ? qsTr("active · %1").arg(Style.timeAgo(row.updatedMs)) : Style.timeAgo(row.updatedMs)
                            color: Style.dim
                            font.family: Style.uiFont
                            font.pixelSize: Style.small
                            font.letterSpacing: Style.letterSpacing
                        }
                    }
                }

                MouseArea {
                    id: rowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        sidebar.openAt(row.index);
                        list.forceActiveFocus();
                    }
                }
            }
        }

        QuietButton {
            Layout.fillWidth: true
            Layout.margins: 12
            text: qsTr("Hide list")
            compact: true
            ToolTip.visible: hovered
            ToolTip.text: "Ctrl+B"
            onClicked: win.setSidebar(false)
        }
    }
}
