import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// One quiet line about the open chat's tokens: how full Claude's context
// is (a small meter, always with the number and words), how many tokens the
// chat has used, and which model answered last.
Item {
    id: line
    readonly property var usage: transcript.usage
    readonly property int contextTokens: usage.contextTokens || 0
    readonly property int contextLimit: usage.contextLimit || 200000
    readonly property real used: Math.max(0, Math.min(1, contextTokens / contextLimit))
    readonly property int percent: Math.round(used * 100)
    readonly property double total: (usage.inputTokens || 0) + (usage.outputTokens || 0)
    readonly property bool shown: transcript.file !== "" && (contextTokens > 0 || (usage.model || "") !== "")
    // Nearly full: say so in words, and lift the colour a little.
    readonly property bool tight: percent >= 85

    implicitHeight: shown ? Math.max(24, row.implicitHeight + 8) : 0
    visible: shown

    // "1.2M", "640k", "900", in the reader's own number format.
    function human(n) {
        translator.language;
        if (n >= 1e6)
            return qsTr("%1M").arg((n / 1e6).toLocaleString(Qt.locale(), 'f', n >= 1e7 ? 0 : 1));
        if (n >= 1e3)
            return qsTr("%1k").arg((n / 1e3).toLocaleString(Qt.locale(), 'f', 0));
        return n.toLocaleString(Qt.locale(), 'f', 0);
    }
    function exact(n) {
        translator.language;
        return n.toLocaleString(Qt.locale(), 'f', 0);
    }

    // "claude-opus-5-5" → "Opus 5.5"; "claude-sonnet-4-5-20250929[1m]" →
    // "Sonnet 4.5 (1M)"; anything unexpected is shown as it is.
    function friendlyModel(id) {
        if (!id)
            return "";
        let rest = id.replace(/^claude-/, "");
        const big = /\[1m\]$/i.test(rest);
        rest = rest.replace(/\[1m\]$/i, "").replace(/-\d{8}$/, "");
        const parts = rest.split("-");
        const family = parts.filter(p => /^[a-z]+$/i.test(p));
        const numbers = parts.filter(p => /^\d+$/.test(p));
        if (family.length !== 1)
            return id;
        const name = family[0].charAt(0).toUpperCase() + family[0].slice(1);
        let out = numbers.length ? name + " " + numbers.join(".") : name;
        if (big)
            out += " " + qsTr("(1M context)");
        return out;
    }

    RowLayout {
        id: row
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Style.pad
        anchors.rightMargin: Style.pad
        spacing: Style.gap

        // Context meter: a bar, the number, and what it means.
        Item {
            Layout.preferredWidth: meterRow.implicitWidth
            Layout.preferredHeight: meterRow.implicitHeight
            visible: line.contextTokens > 0
            HoverHandler { id: meterHover }
            ToolTip.visible: meterHover.hovered
            ToolTip.delay: 300
            ToolTip.text: qsTr("Claude's context holds %1 of %2 tokens. When it fills up, Claude summarises older messages.")
                          .arg(line.exact(line.contextTokens)).arg(line.exact(line.contextLimit))
            Row {
                id: meterRow
                spacing: 6
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Context")
                    color: Style.faint
                    font.family: Style.uiFont
                    font.pixelSize: Style.small
                    font.letterSpacing: Style.letterSpacing
                }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.round(Style.base * 4)
                    height: 6
                    radius: 3
                    color: Style.raised
                    border.color: Style.line
                    Rectangle {
                        width: Math.max(height, parent.width * line.used)
                        height: parent.height
                        radius: 3
                        color: line.tight ? Style.warnText : Style.dim
                        Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                    }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: line.tight ? qsTr("%1% full, nearly out of room").arg(line.percent)
                                     : qsTr("%1% full").arg(line.percent)
                    color: line.tight ? Style.warnText : Style.dim
                    font.family: Style.uiFont
                    font.pixelSize: Style.small
                    font.letterSpacing: Style.letterSpacing
                }
            }
        }

        Text {
            visible: line.total > 0
            text: "·"
            color: Style.faint
            font.pixelSize: Style.small
        }
        Text {
            visible: line.total > 0
            // The token total counts the same cached text again on every
            // turn, so it reads as alarming and means little. How many
            // times you've asked is what you can act on; the tokens stay
            // in the tooltip for the curious.
            text: qsTr("%n messages from you", "", line.usage.turns || 0)
            color: Style.dim
            font.family: Style.uiFont
            font.pixelSize: Style.small
            font.letterSpacing: Style.letterSpacing
            HoverHandler { id: totalHover }
            ToolTip.visible: totalHover.hovered
            ToolTip.delay: 300
            ToolTip.text: qsTr("Claude wrote %1 tokens. It read %2, mostly the same saved context again each turn.")
                          .arg(line.exact(line.usage.outputTokens || 0)).arg(line.exact(line.usage.inputTokens || 0))
        }
        Item { Layout.fillWidth: true }
        Text {
            visible: (line.usage.model || "") !== ""
            Layout.maximumWidth: implicitWidth
            text: line.friendlyModel(line.usage.model || "")
            elide: Text.ElideRight
            color: Style.dim
            font.family: Style.uiFont
            font.pixelSize: Style.small
            font.letterSpacing: Style.letterSpacing
            HoverHandler { id: modelHover }
            ToolTip.visible: modelHover.hovered
            ToolTip.delay: 300
            ToolTip.text: qsTr("Model that wrote the last answer: %1").arg(line.usage.model || "")
        }
    }
}
