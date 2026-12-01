pragma Singleton

import QtCore
import QtQuick

// Shared look for War Room: one place for colours, fonts, and sizes, tuned
// for calm, easy reading (the app is built for a dyslexic reader first).
QtObject {
    id: style

    // Remembered between runs.
    property Settings settings: Settings {
        category: "look"
        property int fontSize: 16
        property bool codeFontEverywhere: false
        property bool wrapDiff: true
        property bool sidebarOpen: true
        property real chatSplit: 0.55
    }

    // The first reading-friendly family that is installed wins.
    readonly property var readingCandidates: ["Atkinson Hyperlegible Next", "Atkinson Hyperlegible",
        "Lexend", "OpenDyslexic", "Adwaita Sans"]
    readonly property string readingFont: {
        const installed = Qt.fontFamilies();
        for (const name of readingCandidates)
            if (installed.indexOf(name) >= 0)
                return name;
        return "Sans Serif";
    }
    readonly property string codeFont: "JetBrainsMono Nerd Font"
    readonly property string uiFont: settings.codeFontEverywhere ? codeFont : readingFont

    // Sizes follow the user's chosen base size (13–24 px).
    readonly property int base: settings.fontSize
    readonly property int small: Math.max(12, Math.round(base * 0.875))
    readonly property int title: Math.round(base * 1.2)
    readonly property int code: Math.max(12, base - 1)
    readonly property real lineHeight: 1.45
    readonly property real letterSpacing: 0.3
    readonly property int rowHeight: Math.max(36, Math.round(base * 2.5))
    readonly property int gap: Math.round(base * 0.75)
    readonly property int pad: base

    function grow() { settings.fontSize = Math.min(24, settings.fontSize + 1) }
    function shrink() { settings.fontSize = Math.max(13, settings.fontSize - 1) }

    // Colours. Dark and calm; the accent comes from the Omarchy theme.
    readonly property color window: "#101315"
    readonly property color panel: "#15191c"
    readonly property color raised: "#1c2125"
    readonly property color hover: "#232a2f"
    readonly property color line: "#2a3136"
    readonly property color selected: "#252d33"
    readonly property color button: "#262d32"
    readonly property color buttonHover: "#313a40"
    readonly property color text: "#e7eaec"
    readonly property color dim: "#a9b1b8"
    readonly property color faint: "#7f8a92"

    readonly property color removedBg: "#3a1d1f"
    readonly property color removedBar: "#e5534b"
    readonly property color addedBg: "#1b3326"
    readonly property color addedBar: "#57ab5a"
    readonly property color hunkBg: "#1a2430"
    readonly property color errorBg: "#3a1d1f"
    readonly property color warnText: "#f0b86e"

    // `c` with alpha `a`, for soft accent tints.
    function tint(c, a) {
        const q = Qt.lighter(c, 1.0);
        return Qt.rgba(q.r, q.g, q.b, a);
    }

    // Ticks so "5 min ago" stays true without reloading anything.
    property double now: Date.now()
    property Timer clock: Timer {
        interval: 30000
        running: true
        repeat: true
        onTriggered: style.now = Date.now()
    }

    function timeAgo(ms) {
        if (!ms)
            return "";
        const minutes = Math.floor((now - ms) / 60000);
        if (minutes < 1)
            return qsTr("just now");
        if (minutes < 60)
            return qsTr("%n min ago", "", minutes);
        const hours = Math.floor(minutes / 60);
        if (hours < 24)
            return qsTr("%n hours ago", "", hours);
        const days = Math.floor(hours / 24);
        if (days < 7)
            return qsTr("%n days ago", "", days);
        return new Date(ms).toLocaleDateString(Qt.locale(), Locale.ShortFormat);
    }

    // Plain words for git's file states.
    function statusWord(status) {
        switch (status) {
        case "added":
        case "untracked": return qsTr("new");
        case "deleted": return qsTr("deleted");
        case "renamed": return qsTr("renamed");
        case "conflicted": return qsTr("conflict");
        default: return qsTr("edited");
        }
    }
    function statusColor(status) {
        switch (status) {
        case "added":
        case "untracked": return addedBar;
        case "deleted": return removedBar;
        case "conflicted": return warnText;
        default: return "#6cb6ff";
        }
    }

    function fileName(path) {
        const i = path.lastIndexOf("/");
        return i >= 0 ? path.slice(i + 1) : path;
    }
    function dirName(path) {
        const i = path.lastIndexOf("/");
        return i > 0 ? path.slice(0, i) : "";
    }
    // "/home/me/code/app" → "~/code/app" when we can tell the home folder.
    readonly property string home: String(StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace(/^file:\/\//, "")
    function shortPath(path) {
        return home && (path === home || path.startsWith(home + "/")) ? "~" + path.slice(home.length) : path;
    }
}
