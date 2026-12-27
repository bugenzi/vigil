pragma Singleton

import QtCore
import QtQuick
import QtQuick.Controls

// Shared look for Vigil: one place for colours, fonts, and sizes, tuned
// for calm, easy reading (the app is built for a dyslexic reader first).
QtObject {
    id: style

    // Remembered between runs.
    property Settings settings: Settings {
        category: "look"
        property int fontSize: 15
        property bool codeFontEverywhere: false
        property bool wrapDiff: true
        property bool sidebarOpen: true
        property real chatSplit: 0.55
        // Less movement: no pulse on working chats, no sliding steps.
        property bool reduceMotion: false
        // Less colour: steps, commands and code in plain greys.
        property bool lessColour: false
        // The board's welcome was read and put away ("Got it").
        property bool welcomeDone: false
        // The chat list's width in px, dragged by hand; 0 is the default.
        property int sidebarWidth: 0
        // Projects folded shut in the chat list, by folder, as JSON.
        property string collapsedProjects: "[]"
        // Bumped when the defaults change, so old saved values move once.
        property int version: 0

        // 16 px felt big on small laptops and 14 px a little small, so the
        // default is now 15 px. People still on an old default move once;
        // a size picked on purpose is kept.
        Component.onCompleted: {
            if (version < 3) {
                if (fontSize === 16 || fontSize === 14)
                    fontSize = 15;
                version = 3;
            }
        }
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

    // Sizes follow the user's chosen base size (13–24 px). Tuned to stay
    // readable but compact on a 14-inch laptop at 1.5× scale.
    readonly property int base: settings.fontSize
    readonly property int small: Math.max(12, Math.round(base * 0.86))
    readonly property int title: Math.round(base * 1.15)
    readonly property int code: Math.max(12, base - 1)
    readonly property real lineHeight: 1.4
    readonly property real letterSpacing: 0.3
    // Heights and spaces sit on a 4 px grid, so edges line up across panes.
    function grid(v) { return Math.round(v / 4) * 4 }
    readonly property int rowHeight: Math.max(32, grid(base * 2.4))
    readonly property int buttonHeight: Math.max(28, grid(base * 2))
    // The one height every pane's top bar shares.
    readonly property int barHeight: buttonHeight + 16
    readonly property int gap: base >= 20 ? 12 : 8
    readonly property int pad: base >= 18 ? 16 : 12
    // Corners follow the desktop (theme.radius), capped so small things
    // don't turn into pills.
    readonly property int radius: Math.min(8, theme.radius)
    readonly property int radiusSmall: Math.min(6, theme.radius)
    // How long hover and selection changes take: quick, but not a jump.
    readonly property int fast: 140
    // The chat list: roomy by default, so titles get two calm lines; drag
    // its edge to change it (remembered).
    readonly property int sidebarDefaultWidth: Math.max(300, Math.min(360, grid(base * 21.5)))
    readonly property int sidebarMinWidth: Math.max(240, grid(base * 16))
    readonly property int sidebarMaxWidth: Math.max(sidebarMinWidth, grid(base * 40))
    // In the list: each project's monogram badge, the thin line in its
    // colour that ties its chats to it, and where the chats' words start.
    readonly property int badgeSize: Math.round(base * 1.9)
    readonly property int spineX: pad + Math.round(badgeSize / 2) - 1
    readonly property int listIndent: pad + badgeSize + gap + 4
    readonly property int sidebarWidth: settings.sidebarWidth > 0
                                        ? Math.max(sidebarMinWidth, Math.min(sidebarMaxWidth, settings.sidebarWidth))
                                        : sidebarDefaultWidth

    // Scrolling. One wheel notch moves about three lines; a touchpad moves
    // the content exactly as far as the fingers did.
    readonly property int wheelStep: Math.round(base * lineHeight * 3)
    readonly property real flickDeceleration: 4000
    readonly property real maxFlickVelocity: 5000
    readonly property int scrollBarWidth: 8

    // The furthest a Flickable may scroll each way, margins included.
    function minY(f) { return f.originY - f.topMargin }
    function maxY(f) { return Math.max(minY(f), f.originY + f.contentHeight + f.bottomMargin - f.height) }
    function minX(f) { return f.originX - f.leftMargin }
    function maxX(f) { return Math.max(minX(f), f.originX + f.contentWidth + f.rightMargin - f.width) }

    // Scrolls `f` to `y`, gliding with `anim` (a NumberAnimation on
    // contentY) or jumping straight there.
    function scrollTo(f, anim, y, glide) {
        y = Math.max(minY(f), Math.min(maxY(f), y));
        if (!glide || !anim) {
            if (anim)
                anim.stop();
            f.contentY = y;
            return y;
        }
        anim.to = y;
        anim.restart();
        return y;
    }
    // Adds to where a glide is already heading, so fast wheel turns add up
    // instead of restarting from wherever the glide happened to be.
    function scrollBy(f, anim, dy, glide) {
        const from = anim && anim.running ? anim.to : f.contentY;
        return scrollTo(f, anim, from + dy, glide);
    }

    // The deepest Flickable under (x, y) in `f` that can still scroll by
    // `dy`, such as a long tool output box; null when there is none.
    function innerScroller(f, x, y, dy) {
        let item = f.contentItem;
        let p = f.mapToItem(item, x, y);
        let found = null;
        for (let depth = 0; depth < 40; ++depth) {
            const child = item.childAt(p.x, p.y);
            if (!child)
                break;
            p = item.mapToItem(child, p.x, p.y);
            item = child;
            if (item.flickableDirection !== undefined && item.interactive && item.contentHeight > item.height + 1) {
                const room = dy > 0 ? maxY(item) - item.contentY : item.contentY - minY(item);
                if (room > 0.5)
                    found = item;
            }
        }
        return found;
    }

    // One wheel or touchpad event for `f`, handled the same way in every
    // list. Returns how far it moved vertically.
    function wheel(f, anim, event) {
        const pixel = event.pixelDelta;
        const touchpad = pixel.x !== 0 || pixel.y !== 0;
        let dx = touchpad ? -pixel.x : -event.angleDelta.x / 120 * wheelStep;
        let dy = touchpad ? -pixel.y : -event.angleDelta.y / 120 * wheelStep;
        if ((event.modifiers & Qt.ShiftModifier) && dx === 0) {
            dx = dy;
            dy = 0;
        }
        if (dy !== 0) {
            const inner = innerScroller(f, event.x, event.y, dy);
            if (inner) {
                inner.contentY = Math.max(minY(inner), Math.min(maxY(inner), inner.contentY + dy));
                return 0;
            }
        }
        if (dx !== 0 && f.contentWidth > f.width)
            f.contentX = Math.max(minX(f), Math.min(maxX(f), f.contentX + dx));
        if (dy === 0)
            return 0;
        scrollBy(f, anim, dy, !touchpad);
        return dy;
    }

    function grow() { settings.fontSize = Math.min(24, settings.fontSize + 1) }
    function shrink() { settings.fontSize = Math.max(13, settings.fontSize - 1) }

    // A scroll bar that is always there when the content is longer than the
    // view, wide enough to grab, and calm: brighter while hovered or held.
    // Use as `ScrollBar.vertical: Style.CalmScrollBar {}`.
    component CalmScrollBar: ScrollBar {
        id: bar
        policy: ScrollBar.AsNeeded
        minimumSize: 0.06
        padding: 2
        hoverEnabled: true
        contentItem: Rectangle {
            implicitWidth: 8
            implicitHeight: 8
            radius: 4
            visible: bar.size < 1.0
            color: bar.pressed ? "#c9d0d5" : bar.hovered ? "#a9b1b8" : "#6b767e"
            opacity: bar.pressed || bar.hovered || bar.active ? 0.95 : 0.6
            Behavior on opacity { NumberAnimation { duration: 150 } }
        }
        background: Rectangle {
            implicitWidth: 12
            implicitHeight: 12
            visible: bar.size < 1.0
            color: bar.hovered || bar.pressed ? "#1c2125" : "transparent"
        }
    }

    // Takes over the mouse wheel and touchpad for one list, so every list
    // scrolls the same way and inner boxes don't trap the wheel. Declare it
    // inside the list: `Style.WheelArea { flick: list }`. `glide` is the
    // animation keys can reuse with Style.scrollTo().
    component WheelArea: MouseArea {
        id: area
        property Flickable flick: null
        // Vertical distance of the last wheel step (negative is up).
        signal scrolled(real dy)
        readonly property NumberAnimation glide: NumberAnimation {
            target: area.flick
            property: "contentY"
            duration: 180
            easing.type: Easing.OutCubic
            onFinished: if (area.flick) area.flick.returnToBounds()
        }
        z: 100
        acceptedButtons: Qt.NoButton
        hoverEnabled: false
        Component.onCompleted: if (flick) parent = flick
        anchors.fill: parent
        onWheel: event => {
            if (!flick)
                return;
            area.scrolled(Style.wheel(flick, glide, event));
        }
    }

    // Colours. Dark and calm; the accent comes from the Omarchy theme and is
    // kept for the few things that matter: the selection, the main button,
    // and what Claude is working on. Surfaces step up in small amounts
    // instead of being boxed in, and dividers are 1 px hairlines.
    readonly property color window: "#0e1113"
    readonly property color panel: "#13171a"
    readonly property color raised: "#191e22"
    readonly property color hover: "#1d2327"
    readonly property color line: "#232a2f"
    readonly property color hairline: "#1f2529"
    readonly property color selected: "#20272c"
    readonly property color button: "#1b2024"
    readonly property color buttonHover: "#252c31"
    readonly property color text: "#e6e9eb"
    readonly property color dim: "#a5aeb5"
    readonly property color faint: "#7d8890"

    // The graph: a slightly deeper canvas, soft grey links, and muted
    // folder colours that never carry meaning alone (the legend names them).
    readonly property color graphBg: "#0b0e10"
    readonly property color graphLink: "#77828a"
    readonly property color graphLabel: "#bcc4ca"
    readonly property var groupColors: ["#7ea6d8", "#86c29b", "#d6b07a", "#b59ad6", "#d68f9e", "#78c2c2", "#c4c47c", "#9fb0c2"]
    readonly property color groupNeutral: "#98a2a9"

    // Removed and added lines: a thin coloured edge, a − or +, and only a
    // breath of tint, so a diff reads like ink rather than paint.
    readonly property color removedBg: "#1c1516"
    readonly property color removedBar: "#d4705c"
    readonly property color addedBg: "#141a16"
    readonly property color addedBar: "#8fb093"
    readonly property color hunkBg: "#141a1e"
    readonly property color errorBg: "#1c1516"
    // Warnings lift toward bone instead of turning orange.
    readonly property color warnText: "#d8c8a6"
    // Links: the theme's accent softened toward the text colour, so they
    // read on the dark background and still stand out. Always underlined.
    readonly property color link: Qt.tint(text, tint(theme.accent, 0.7))
    // Skills are printed in bone, the second ink, so they stand apart from
    // file edits (the accent) and errors (red). Always with a word beside it.
    readonly property color skillTone: "#cdbf9c"
    // Card backgrounds: your own skills barely warmed, other skills bare.
    readonly property color skillBg: Qt.tint(panel, tint(skillTone, 0.04))
    readonly property color skillBgSoft: "transparent"

    // A kind of step's colour (Ink.kindOf: run, edit, read, agent, web,
    // skill), from the theme's palette and readable as text. Always beside
    // the kind's word and shape. Plain grey with "Less colour".
    function kindTone(kind) {
        if (settings.lessColour)
            return dim;
        if (kind === "skill")
            return skillTone;
        const ink = theme.ink || {};
        return ink[kind] || dim;
    }
    // Colours for Ink.highlight (code) and Ink.command (a shell command),
    // as "#rrggbb" strings. Comments stay quiet; flags dimmer than words.
    readonly property var codeColors: settings.lessColour ? ({}) : ({
        keyword: String((theme.ink || {}).keyword || text),
        string: String((theme.ink || {}).string || text),
        number: String((theme.ink || {}).number || text),
        comment: String(faint)
    })
    readonly property var commandColors: settings.lessColour ? ({}) : ({
        name: String(kindTone("run")),
        flag: String(faint),
        string: String(Qt.tint(dim, tint((theme.ink || {}).string || dim, 0.35)))
    })

    // A project's own colour, from its stable number (ChatList.hue) and the
    // theme's palette. Always beside its name and monogram, never alone.
    function projectTone(hue) {
        const p = theme.palette || [];
        return p.length ? p[Math.abs(hue || 0) % p.length] : groupNeutral;
    }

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

    // Token counts, short and plain: 980, 34 k, 1.2 M.
    function tokens(n) {
        n = Math.round(n || 0);
        if (n < 1000)
            return String(n);
        if (n < 1000000)
            return (n < 10000 ? (n / 1000).toFixed(1).replace(/\.0$/, "") : Math.round(n / 1000)) + " k";
        return (n < 10000000 ? (n / 1000000).toFixed(1).replace(/\.0$/, "") : Math.round(n / 1000000)) + " M";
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
        default: return Qt.tint(dim, tint(theme.accent, 0.6));
        }
    }

    // What a chat needs, from its map in sessions.sessions:
    //   "waiting"   Claude asks to run something and waits for your OK
    //   "yourturn"  Claude finished and you haven't looked yet
    //   "working", "done", or "idle" (stopped or long quiet)
    // A chat running here is working whatever its log says.
    function chatState(s) {
        if (!s)
            return "idle";
        if ((chat.runningIds || []).indexOf(s.id) >= 0)
            return "working";
        // Asking through Vigil's hook counts too, even before the log says so.
        if (s.state === "waiting" || (steering.requests || {})[s.id])
            return "waiting";
        if (s.unread)
            return "yourturn";
        return s.state || "idle";
    }
    function chatStateWord(state) {
        switch (state) {
        case "waiting": return qsTr("Needs your OK");
        case "yourturn": return qsTr("Your turn");
        case "working": return qsTr("Working");
        case "done": return qsTr("Done");
        default: return "";
        }
    }
    function needsYou(state) { return state === "waiting" || state === "yourturn" }

    function fileName(path) {
        const i = path.lastIndexOf("/");
        return i >= 0 ? path.slice(i + 1) : path;
    }
    // A chat's title cut to a short name for a marker: "Checkout button…".
    function shortTitle(title) {
        const t = (title || "").trim();
        return t.length > 22 ? t.slice(0, 21).trim() + "…" : t;
    }
    // A local path as a file:// address, safe for names with # or spaces.
    function fileUrl(path) {
        return path ? "file://" + path.split("/").map(encodeURIComponent).join("/") : "";
    }
    // Markdown headings render far bigger than body text, which shouts and
    // breaks the reading rhythm. Turn them into bold lines of normal size,
    // leaving fenced code blocks alone.
    function calmMarkdown(md) {
        if (!md)
            return "";
        let inCode = false;
        return md.split("\n").map(line => {
            if (/^\s*(```|~~~)/.test(line)) {
                inCode = !inCode;
                return line;
            }
            if (inCode)
                return line;
            const m = /^\s{0,3}#{1,6}\s+(.*?)\s*#*\s*$/.exec(line);
            return linkify(m && m[1] ? "**" + m[1] + "**" : line);
        }).join("\n");
    }

    // Makes bare web addresses clickable, as they are in a browser or the
    // Claude app; Qt's Markdown only links ones written as <url> or [text](url).
    // Addresses inside `code`, or already part of a link, are left alone, and
    // trailing punctuation stays outside the link.
    function linkify(line) {
        if (line.indexOf("http") < 0)
            return line;
        const bare = /(^|[^(<\[\w\/])(https?:\/\/[^\s<>()\[\]`]*[^\s<>()\[\]`.,;:!?'"*_])/g;
        return line.split("`").map((seg, i) => i % 2 ? seg : seg.replace(bare, "$1<$2>")).join("`");
    }

    // Splits Markdown into text parts and fenced code blocks, so code can be
    // shown in its own box with a Copy button, like the Claude app.
    // Returns [{ kind: "text", text }, { kind: "code", lang, text }].
    function splitMarkdown(md) {
        const parts = [];
        if (!md)
            return parts;
        let text = [], code = null, fence = "";
        const flushText = () => {
            const t = text.join("\n").trim();
            if (t)
                parts.push({ kind: "text", text: t });
            text = [];
        };
        for (const line of md.split("\n")) {
            const open = /^\s*(```+|~~~+)\s*([\w+#.-]*)/.exec(line);
            if (code === null && open) {
                flushText();
                fence = open[1];
                code = { kind: "code", lang: open[2] || "", lines: [] };
            } else if (code !== null && line.trim().startsWith(fence) && line.trim().replace(/[`~]/g, "") === "") {
                parts.push({ kind: "code", lang: code.lang, text: code.lines.join("\n") });
                code = null;
            } else if (code !== null) {
                code.lines.push(line);
            } else {
                text.push(line);
            }
        }
        // A reply still being written can end inside a code block.
        if (code !== null)
            parts.push({ kind: "code", lang: code.lang, text: code.lines.join("\n") });
        flushText();
        return parts;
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
