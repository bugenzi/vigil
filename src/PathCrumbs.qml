import QtCore
import QtQuick
import QtQuick.Controls

// A folder path as clickable pieces: "~ / code / app". Clicking a piece
// hands back the full path up to it.
Row {
    id: crumbs
    clip: true
    property string path: ""
    property string tip: ""
    // The last piece is a file name, shown bold.
    property bool lastIsFile: false
    signal segmentClicked(string fullPath)

    spacing: 2

    // Pieces start at `base` when the path is inside it (shown by its
    // name), else at the home folder ("~"). Long paths keep their last
    // `maxParts` pieces after a clickable "…".
    property string base: ""
    property bool showBase: true
    readonly property string home: String(StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace(/^file:\/\//, "")
    property int maxParts: 0

    readonly property var parts: {
        const p = path;
        if (!p)
            return [];
        let start = "";
        let first = null;
        if (base && (p === base || p.startsWith(base + "/"))) {
            start = base;
            first = showBase ? { label: Style.fileName(base), full: base } : null;
        } else {
            if (home && (p === home || p.startsWith(home + "/"))) {
                start = home;
                first = { label: "~", full: home };
            }
        }
        const rest = p.slice(start.length).split("/").filter(x => x.length);
        let out = first ? [first] : [];
        let acc = start;
        for (const r of rest) {
            acc += "/" + r;
            out.push({ label: r, full: acc });
        }
        if (maxParts > 0 && out.length > maxParts) {
            const kept = out.slice(out.length - maxParts);
            const before = out[out.length - maxParts - 1];
            out = [{ label: "…", full: before.full }].concat(kept);
        }
        return out;
    }

    Repeater {
        model: crumbs.parts
        delegate: Row {
            required property var modelData
            required property int index
            spacing: 2
            Text {
                visible: index > 0
                text: "/"
                color: Style.faint
                font.family: Style.uiFont
                font.pixelSize: Style.small
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                id: piece
                readonly property bool last: index === crumbs.parts.length - 1
                text: modelData.label
                color: pieceMouse.containsMouse ? theme.accent : (last ? Style.text : Style.dim)
                font.family: Style.uiFont
                font.pixelSize: Style.small
                font.letterSpacing: Style.letterSpacing
                font.weight: last && crumbs.lastIsFile ? Font.DemiBold : Font.Normal
                font.underline: pieceMouse.containsMouse
                topPadding: 3
                bottomPadding: 3
                MouseArea {
                    id: pieceMouse
                    anchors.fill: parent
                    anchors.margins: -3
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: crumbs.segmentClicked(modelData.full)
                    ToolTip.visible: containsMouse && crumbs.tip !== ""
                    ToolTip.text: crumbs.tip
                    ToolTip.delay: 600
                }
            }
        }
    }
}
