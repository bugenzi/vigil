import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// How much you have used Claude Code: today and this week in big
// numbers, a small bar per day, which models did the work, and which
// projects and chats used the most. Read from your chat logs on this
// computer; nothing is sent anywhere. Esc closes it.
Popup {
    id: panel
    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(parent.width - 48, Style.base * 46)
    height: Math.min(parent.height - 48, content.implicitHeight + 2 * padding)
    modal: true
    focus: true
    padding: Style.pad + 8
    Material.theme: Material.Dark
    Material.roundedScale: theme.radius
    Overlay.modal: Rectangle { color: "#b0080a0c" }
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    background: Rectangle {
        color: Style.panel
        radius: theme.radius
        border.color: Style.hairline
    }

    onOpened: usage.refresh()

    readonly property var r: usage.report || ({})
    readonly property var today: r.today || ({})
    readonly property var week: r.week || ({})
    readonly property var days: r.days || []
    readonly property real dayMax: Math.max(1, ...days.map(d => d.input + d.output))
    readonly property real weekMost: (week.input || 0) + (week.output || 0)

    // "Claude Opus 5.5" from "claude-opus-5-5".
    function modelName(id) {
        const m = /^claude-([a-z]+)-(\d+)(?:-(\d+))?/.exec(id || "");
        if (!m)
            return id || qsTr("Unknown");
        return "Claude " + m[1].charAt(0).toUpperCase() + m[1].slice(1) + " " + m[2] + (m[3] && m[3].length < 3 ? "." + m[3] : "");
    }
    function dayName(iso, i) {
        if (i === days.length - 1)
            return qsTr("Today");
        return Qt.locale().dayName(new Date(iso + "T12:00:00").getDay(), Locale.ShortFormat);
    }

    // A label, a big number and a quiet line under it.
    component BigNumber: ColumnLayout {
        property string label
        property var totals: ({})
        Layout.fillWidth: true
        spacing: 2
        Text {
            text: parent.label
            color: Style.dim
            font.family: Style.uiFont
            font.pixelSize: Style.small
            font.weight: Font.Medium
            font.letterSpacing: Style.letterSpacing
        }
        Text {
            text: Style.tokens((parent.totals.input || 0) + (parent.totals.output || 0))
            color: Style.text
            font.family: Style.uiFont
            font.pixelSize: Math.round(Style.base * 2.4)
            font.weight: Font.DemiBold
        }
        Text {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: qsTr("tokens: %1 in, %2 out").arg(Style.tokens(parent.totals.input || 0)).arg(Style.tokens(parent.totals.output || 0))
            color: Style.text
            font.family: Style.uiFont
            font.pixelSize: Style.small
            font.letterSpacing: Style.letterSpacing
        }
        Text {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: qsTr("cache: %1 read, %2 saved").arg(Style.tokens(parent.totals.cacheRead || 0)).arg(Style.tokens(parent.totals.cacheWrite || 0))
                  + "  ·  " + qsTr("%n replies", "", parent.totals.replies || 0)
            color: Style.dim
            font.family: Style.uiFont
            font.pixelSize: Style.small
            font.letterSpacing: Style.letterSpacing
        }
    }

    // One line of a ranked list: words on the left, a number and a thin
    // bar for its share of the week.
    component ShareRow: ColumnLayout {
        property string label
        property string note
        property real value: 0
        property alias badge: badgeSlot.data
        Layout.fillWidth: true
        spacing: 3
        RowLayout {
            Layout.fillWidth: true
            spacing: Style.gap
            Item {
                id: badgeSlot
                visible: children.length > 0
                implicitWidth: childrenRect.width
                implicitHeight: childrenRect.height
            }
            Text {
                Layout.fillWidth: true
                text: parent.parent.label
                elide: Text.ElideRight
                color: Style.text
                font.family: Style.uiFont
                font.pixelSize: Style.base
                font.letterSpacing: Style.letterSpacing
            }
            Text {
                visible: text !== ""
                text: parent.parent.note
                color: Style.dim
                font.family: Style.uiFont
                font.pixelSize: Style.small
            }
            Text {
                text: Style.tokens(parent.parent.value)
                color: Style.text
                font.family: Style.uiFont
                font.pixelSize: Style.base
                font.weight: Font.Medium
            }
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 4
            radius: 2
            color: Style.hairline
            Rectangle {
                width: parent.width * Math.min(1, parent.parent.value / Math.max(1, panel.weekMost))
                height: parent.height
                radius: 2
                color: Style.dim
            }
        }
    }

    Flickable {
        id: flick
        anchors.fill: parent
        contentHeight: content.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: Style.CalmScrollBar {}
        Style.WheelArea { flick: flick }

        ColumnLayout {
            id: content
            width: flick.width - 8
            spacing: Style.gap + 4

            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Usage")
                    color: Style.text
                    font.family: Style.uiFont
                    font.pixelSize: Style.title
                    font.weight: Font.DemiBold
                    font.letterSpacing: Style.letterSpacing
                }
                Text {
                    visible: usage.busy
                    text: qsTr("Reading…")
                    color: Style.dim
                    font.family: Style.uiFont
                    font.pixelSize: Style.small
                }
                QuietButton {
                    compact: true
                    text: qsTr("Close")
                    onClicked: panel.close()
                }
            }
            BodyText {
                Layout.fillWidth: true
                color: Style.dim
                font.pixelSize: Style.small
                text: qsTr("Counted from your chat logs on this computer. Nothing is sent anywhere. A token is about three quarters of a word.")
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Style.pad * 2
                BigNumber { label: qsTr("Today"); totals: panel.today }
                BigNumber { label: qsTr("Last 7 days"); totals: panel.week }
            }

            // A small bar per day, tokens in and out, today last.
            SectionLabel { Layout.fillWidth: true; text: qsTr("Each day") }
            RowLayout {
                Layout.fillWidth: true
                spacing: Style.gap
                Repeater {
                    model: panel.days
                    delegate: ColumnLayout {
                        id: dayCol
                        required property var modelData
                        required property int index
                        readonly property real most: modelData.input + modelData.output
                        Layout.fillWidth: true
                        spacing: 4
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: dayCol.most > 0 ? Style.tokens(dayCol.most) : "–"
                            color: Style.dim
                            font.family: Style.uiFont
                            font.pixelSize: Style.small
                        }
                        Item {
                            Layout.fillWidth: true
                            implicitHeight: Style.base * 5
                            Rectangle {
                                anchors.bottom: parent.bottom
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: Math.min(parent.width, Style.base * 2)
                                height: Math.max(2, parent.height * dayCol.most / panel.dayMax)
                                radius: Math.min(3, theme.radius)
                                color: dayCol.index === panel.days.length - 1 ? Style.text : Style.dim
                            }
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: panel.dayName(dayCol.modelData.date, dayCol.index)
                            color: dayCol.index === panel.days.length - 1 ? Style.text : Style.dim
                            font.family: Style.uiFont
                            font.pixelSize: Style.small
                            font.weight: dayCol.index === panel.days.length - 1 ? Font.DemiBold : Font.Normal
                        }
                    }
                }
            }

            SectionLabel { Layout.fillWidth: true; text: qsTr("Models, last 7 days") }
            Repeater {
                model: panel.r.models || []
                delegate: ShareRow {
                    required property var modelData
                    label: panel.modelName(modelData.model)
                    note: qsTr("%1% of output").arg(Math.round(100 * modelData.output / Math.max(1, panel.week.output || 0)))
                    value: modelData.input + modelData.output
                }
            }

            SectionLabel { Layout.fillWidth: true; text: qsTr("Projects, last 7 days") }
            Repeater {
                model: panel.r.projects || []
                delegate: ShareRow {
                    required property var modelData
                    label: modelData.project
                    value: modelData.input + modelData.output
                    badge: ProjectBadge {
                        size: Math.round(Style.base * 1.5)
                        monogram: chatList.monogram(modelData.project)
                        hue: chatList.hue(chatList.groupKey(modelData.cwd || "", modelData.project))
                    }
                }
            }

            SectionLabel { Layout.fillWidth: true; text: qsTr("Chats that used the most, last 7 days") }
            Repeater {
                model: (panel.r.chats || []).slice(0, 8)
                delegate: ShareRow {
                    required property var modelData
                    label: sessions.find(modelData.id).title || qsTr("Untitled chat")
                    note: modelData.project || ""
                    value: modelData.input + modelData.output
                }
            }
            BodyText {
                Layout.fillWidth: true
                visible: (panel.week.replies || 0) === 0 && !usage.busy
                color: Style.dim
                text: qsTr("No replies from Claude in the last 7 days.")
            }

            // Plan limits: only from a real source, and Claude Code keeps
            // them to itself, so say where to see them instead of guessing.
            SectionLabel { Layout.fillWidth: true; text: qsTr("Plan limits") }
            BodyText {
                Layout.fillWidth: true
                Layout.bottomMargin: 4
                color: Style.dim
                font.pixelSize: Style.small
                text: qsTr("Vigil can't read your plan's limits: Claude Code doesn't share them with other apps. To see them, type /usage in Claude Code in a terminal.")
            }
        }
    }
}
