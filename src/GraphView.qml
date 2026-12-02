import QtCore
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "GraphSim.js" as Sim

// What Claude touched in this chat, drawn like Obsidian's graph: your
// prompts (numbered squares) linked to the files Claude read or changed
// (circles). It lays itself out with soft physics, settles, and stops.
// Hover a node to light it and its neighbours; click it for details.
Rectangle {
    id: view
    objectName: "graphView"
    color: Style.graphBg
    clip: true

    // True while the graph fills the whole window.
    property bool big: false
    signal bigRequested(bool on)
    signal showChanges(string path)
    signal showInChat(int row)

    // A faint paper grain behind the map only, like a printed sheet; never
    // over words.
    Image {
        anchors.fill: parent
        source: "qrc:/grain.png"
        fillMode: Image.Tile
        opacity: 0.06
        smooth: false
    }

    property var sim: Sim.create()
    property string hoverId: ""
    property string selectedId: ""
    // A folder hovered in the legend lights its files.
    property var legendGroup: null
    readonly property string focusId: hoverId || selectedId

    // Camera: the world point in the middle of the view, and the zoom.
    property real camX: 0
    property real camY: 0
    property real zoom: 1
    // Follows the layout until the user moves the camera themselves.
    property bool autoFit: true
    // Bumped on every paint, so overlays placed on nodes follow them.
    property int frame: 0
    // Width of the widest label drawn so far in this chat, so "Fit" can
    // leave room for labels on both sides of the graph. It only grows:
    // which labels show depends on the zoom, and the zoom on this, so
    // letting it shrink made the map zoom in and out forever.
    property real labelRoom: 90
    // Bumped whenever the transcript's graph data changes.
    property int revision: 0

    // Files git still shows as changed, so the map can say what is left to
    // review or commit.
    readonly property var uncommitted: {
        const set = {};
        for (const f of repo.files)
            set[f.absPath] = true;
        return set;
    }
    onUncommittedChanged: canvas.requestPaint()

    property int nodeCount: 0
    property int turnCount: 0
    property int fileCount: 0
    property var activeIds: []
    readonly property var selectedNode: {
        frame;
        return selectedId && sim.byId[selectedId] ? sim.byId[selectedId] : null;
    }
    readonly property var hoverNode: {
        frame;
        return hoverId && sim.byId[hoverId] ? sim.byId[hoverId] : null;
    }

    Settings {
        id: saved
        category: "graph"
        property bool legendOpen: false
        property bool legendOpenBig: true
    }

    // ---- Data -------------------------------------------------------------

    // Only prompts that led Claude to a file belong on the map; the rest
    // (questions, commands) would just float around as noise.
    function syncGraph() {
        const links = transcript.graphLinks;
        const linked = {};
        for (const l of links)
            linked[l.from] = true;
        const nodes = transcript.graphNodes.filter(n => n.kind !== "turn" || linked[n.id]);
        Sim.sync(sim, nodes, links, Date.now());
        let turns = 0, files = 0;
        const active = [];
        for (const n of sim.nodes) {
            if (n.kind === "turn")
                ++turns;
            else
                ++files;
            if (n.data.active)
                active.push(n.id);
        }
        turnCount = turns;
        fileCount = files;
        nodeCount = sim.nodes.length;
        activeIds = active;
        ++revision;
        if (selectedId && !sim.byId[selectedId])
            selectedId = "";
        if (hoverId && !sim.byId[hoverId])
            hoverId = "";
        wake();
    }

    function reset() {
        sim = Sim.create();
        selectedId = "";
        hoverId = "";
        autoFit = true;
        labelRoom = 90;
        zoom = 1;
        camX = 0;
        camY = 0;
        syncGraph();
    }

    Connections {
        target: transcript
        function onWorkChanged() { view.syncGraph() }
        function onLoaded() { view.reset() }
    }
    Component.onCompleted: reset()
    onWidthChanged: wake()
    onHeightChanged: wake()
    onSelectedIdChanged: wake()

    // Lights the focused node and its neighbours, or one folder's files.
    function litSet() {
        if (focusId)
            return Sim.neighbours(sim, focusId);
        if (legendGroup !== null) {
            const set = {};
            for (const n of sim.nodes)
                if (n.kind === "file" && n.data.group === legendGroup)
                    set[n.id] = true;
            return set;
        }
        return null;
    }

    function groupColor(group) {
        if (group === "")
            return Style.groupNeutral;
        const i = sim.groups.indexOf(group);
        return Style.groupColors[Math.max(0, i) % Style.groupColors.length];
    }
    function groupName(group) {
        return group === "" ? qsTr("top folder") : group;
    }

    // ---- Camera -----------------------------------------------------------

    function toWorld(px, py) {
        return { x: (px - width / 2) / zoom + camX, y: (py - height / 2) / zoom + camY };
    }
    function screenX(n) { return (n.x - camX) * zoom + width / 2 }
    function screenY(n) { return (n.y - camY) * zoom + height / 2 }

    // Room the side card takes on the right, so "Fit" keeps nodes clear of it.
    // In the side pane the card is a sheet along the bottom, so the graph
    // keeps its full width; in big view it sits on the right.
    readonly property bool sheet: !big && width < Style.base * 62
    readonly property real cardRoom: card.visible && !sheet ? card.width + 2 * Style.gap : 0
    readonly property real cardBottom: card.visible && sheet ? card.height + 2 * Style.gap : 0

    function fitTarget() {
        const b = Sim.bounds(sim);
        const top = toolbar.height + Style.gap;
        const bottom = cardBottom > 0 ? cardBottom : legend.visible ? Math.min(legend.height, height * 0.3) : 0;
        // A label sits beside its node, on whichever side has room, so the
        // outermost nodes need room for one label on each side.
        const side = Math.min(labelRoom, (width - cardRoom) * 0.22);
        const availW = Math.max(80, width - cardRoom - 2 * Style.pad - 2 * side);
        const availH = Math.max(80, height - top - bottom - 2 * Style.pad);
        const z = Math.max(0.3, Math.min(1.6, Math.min(availW / Math.max(1, b.w), availH / Math.max(1, b.h))));
        // Centre of the free area, in screen units, mapped back to the world.
        const freeCx = (width - cardRoom) / 2;
        const freeCy = top + (height - top - bottom) / 2;
        return {
            zoom: z,
            x: b.x + b.w / 2 - (freeCx - width / 2) / z,
            y: b.y + b.h / 2 - (freeCy - height / 2) / z
        };
    }

    function fit() {
        autoFit = true;
        wake();
    }

    function zoomAt(px, py, factor) {
        const w = toWorld(px, py);
        zoom = Math.max(0.2, Math.min(4, zoom * factor));
        camX = w.x - (px - width / 2) / zoom;
        camY = w.y - (py - height / 2) / zoom;
        autoFit = false;
        wake();
    }

    function select(id) {
        selectedId = id;
        wake();
        if (id)
            Qt.callLater(keepInView, id);
    }

    // When the card opens over the node that was clicked, glide the camera
    // so the node stays in the free part of the view.
    function keepInView(id) {
        const n = sim.byId[id];
        if (!n || autoFit)
            return;
        const sx = screenX(n), sy = screenY(n);
        const freeR = width - cardRoom - Style.pad, freeB = height - cardBottom - Style.pad;
        const top = toolbar.height + Style.pad;
        let dx = 0, dy = 0;
        if (sx > freeR) dx = sx - (width - cardRoom) / 2;
        if (sy > freeB) dy = sy - (top + (height - cardBottom - top) / 2);
        if (sy < top) dy = sy - (top + (height - cardBottom - top) / 2);
        if (dx === 0 && dy === 0)
            return;
        glideX.to = camX + dx / zoom;
        glideY.to = camY + dy / zoom;
        glide.restart();
    }
    ParallelAnimation {
        id: glide
        NumberAnimation { id: glideX; target: view; property: "camX"; duration: 260; easing.type: Easing.OutCubic }
        NumberAnimation { id: glideY; target: view; property: "camY"; duration: 260; easing.type: Easing.OutCubic }
    }
    onCamXChanged: if (glide.running || dive.running) canvas.requestPaint()
    onCamYChanged: if (glide.running || dive.running) canvas.requestPaint()
    onZoomChanged: if (dive.running) canvas.requestPaint()

    // ---- Level of detail --------------------------------------------------
    // Three steps, blended as you zoom so nothing pops:
    //   far   files of one folder merge into a single bubble, "src/ui · 4"
    //   mid   single files; only changed files and prompts keep their names
    //   near  every name, and how often each file was edited
    readonly property real clusterAmount: 1 - smooth(0.42, 0.68, zoom)
    readonly property real nearAmount: smooth(1.25, 1.65, zoom)
    function smooth(a, b, x) {
        const t = Math.max(0, Math.min(1, (x - a) / (b - a)));
        return t * t * (3 - 2 * t);
    }
    // Folder bubbles from the last paint, for the mouse: {group, x, y, r, count}
    // in screen pixels.
    property var clusters: []
    // Clicking a folder bubble flies into that folder.
    function diveInto(c) {
        const w = toWorld(c.x, c.y);
        autoFit = false;
        diveX.to = w.x;
        diveY.to = w.y;
        diveZoom.to = Math.max(1, zoom);
        dive.restart();
    }
    ParallelAnimation {
        id: dive
        NumberAnimation { id: diveX; target: view; property: "camX"; duration: 320; easing.type: Easing.OutCubic }
        NumberAnimation { id: diveY; target: view; property: "camY"; duration: 320; easing.type: Easing.OutCubic }
        NumberAnimation { id: diveZoom; target: view; property: "zoom"; duration: 320; easing.type: Easing.OutCubic }
    }

    // Brings a node into view (used by the side card's file chips).
    function reveal(id) {
        const n = sim.byId[id];
        if (!n)
            return;
        select(id);
        const sx = screenX(n), sy = screenY(n);
        if (sx < Style.pad || sx > width - cardRoom - Style.pad || sy < toolbar.height || sy > height - cardBottom - Style.pad) {
            autoFit = false;
            camX = n.x;
            camY = n.y;
        }
    }

    // ---- Animation loop: runs only while something moves ------------------

    function wake() {
        if (!ticker.running)
            ticker.start();
        canvas.requestPaint();
    }

    Timer {
        id: ticker
        interval: 16
        repeat: true
        onTriggered: view.step()
    }

    function step() {
        let busy = false;
        if (!Sim.settled(sim)) {
            Sim.tick(sim);
            busy = true;
        }
        const lit = litSet();
        const now = Date.now();
        for (const n of sim.nodes) {
            const target = !lit ? 1 : lit[n.id] ? 1 : 0.14;
            if (Math.abs(n.lit - target) > 0.01) {
                n.lit += (target - n.lit) * 0.22;
                busy = true;
            } else {
                n.lit = target;
            }
            if (now - n.born < 500)
                busy = true;
        }
        if (autoFit && sim.nodes.length > 0) {
            const t = fitTarget();
            const dz = t.zoom - zoom, dx = t.x - camX, dy = t.y - camY;
            if (Math.abs(dz) > 0.002 || Math.abs(dx) > 0.3 || Math.abs(dy) > 0.3) {
                zoom += dz * 0.14;
                camX += dx * 0.14;
                camY += dy * 0.14;
                busy = true;
            }
        }
        canvas.requestPaint();
        if (!busy)
            ticker.stop();
    }

    onHoverIdChanged: wake()
    onLegendGroupChanged: wake()
    onCardRoomChanged: if (autoFit) wake()
    onCardBottomChanged: if (autoFit) wake()

    // ---- Drawing ----------------------------------------------------------

    Canvas {
        id: canvas
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative

        function appear(n, now) {
            const t = Math.max(0, Math.min(1, (now - n.born) / 450));
            return 1 - Math.pow(1 - t, 3);
        }

        // A dashed line, drawn by hand so it looks the same everywhere.
        function dashed(ctx, x0, y0, x1, y1, on, off) {
            const dx = x1 - x0, dy = y1 - y0;
            const len = Math.sqrt(dx * dx + dy * dy);
            if (len < 1)
                return;
            const ux = dx / len, uy = dy / len;
            ctx.beginPath();
            for (let d = 0; d < len; d += on + off) {
                const e = Math.min(len, d + on);
                ctx.moveTo(x0 + ux * d, y0 + uy * d);
                ctx.lineTo(x0 + ux * e, y0 + uy * e);
            }
            ctx.stroke();
        }

        function font(px, weight) {
            return weight + " " + px + "px \"" + Style.uiFont + "\"";
        }

        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            ctx.clearRect(0, 0, width, height);
            const sim = view.sim;
            const z = view.zoom;
            const W2 = width / 2, H2 = height / 2;
            const cx = view.camX, cy = view.camY;
            const now = Date.now();
            const focus = view.focusId;
            const sx = x => (x - cx) * z + W2;
            const sy = y => (y - cy) * z + H2;
            // Nodes grow a little with zoom, but less than the distances do,
            // so zooming out still leaves dots you can see and hit.
            const nodeScale = Math.pow(z, 0.75);
            const lineColor = String(Style.graphLink);
            const accent = String(theme.accent);

            // Folders, for the far level: where each folder's files sit, how
            // many there are and how many changed.
            const far = view.clusterAmount, near = view.nearAmount;
            const folders = {};
            if (far > 0.01) {
                for (const n of sim.nodes) {
                    if (n.kind !== "file")
                        continue;
                    const g = n.data.group;
                    const f = folders[g] || (folders[g] = { group: g, x: 0, y: 0, count: 0, edited: 0, lit: 0, ap: 0 });
                    f.x += n.x; f.y += n.y; ++f.count;
                    if (n.data.edits > 0)
                        ++f.edited;
                    f.lit = Math.max(f.lit, n.lit);
                    f.ap = Math.max(f.ap, appear(n, now));
                }
                for (const g in folders) {
                    const f = folders[g];
                    f.x /= f.count; f.y /= f.count;
                    // In screen pixels, so a folder stays easy to see and hit.
                    f.r = 8 + 4.5 * Math.sqrt(f.count);
                }
            }
            const fileFade = 1 - far;

            // Links first, under the nodes.
            ctx.lineCap = "round";
            // Far: one line from each prompt to each folder it touched,
            // thicker for more files.
            if (far > 0.01) {
                const seen = {};
                for (const l of sim.links) {
                    const turn = l.source.kind === "turn" ? l.source : l.target;
                    const file = turn === l.source ? l.target : l.source;
                    if (turn.kind !== "turn" || file.kind !== "file")
                        continue;
                    const key = turn.id + "|" + file.data.group;
                    const e = seen[key] || (seen[key] = { turn: turn, f: folders[file.data.group], n: 0, changed: false });
                    ++e.n;
                    if (l.action !== "read")
                        e.changed = true;
                }
                for (const k in seen) {
                    const e = seen[k];
                    const x0 = sx(e.turn.x), y0 = sy(e.turn.y), x1 = sx(e.f.x), y1 = sy(e.f.y);
                    ctx.globalAlpha = 0.5 * far * Math.min(e.turn.lit, e.f.lit);
                    ctx.strokeStyle = lineColor;
                    ctx.lineWidth = Math.min(5, 1 + Math.log2(e.n));
                    if (!e.changed) {
                        dashed(ctx, x0, y0, x1, y1, 3, 4);
                    } else {
                        ctx.beginPath();
                        ctx.moveTo(x0, y0);
                        ctx.lineTo(x1, y1);
                        ctx.stroke();
                    }
                }
            }
            for (const l of sim.links) {
                const s = l.source, t = l.target;
                const a = Math.min(s.lit, t.lit) * Math.min(appear(s, now), appear(t, now))
                          * (s.kind === "file" || t.kind === "file" ? fileFade : 1);
                if (a < 0.02)
                    continue;
                const on = focus && (s.id === focus || t.id === focus);
                let x0 = sx(s.x), y0 = sy(s.y), x1 = sx(t.x), y1 = sy(t.y);
                const dx = x1 - x0, dy = y1 - y0;
                const len = Math.sqrt(dx * dx + dy * dy) || 1;
                // Stop at the node edges, so lines don't cross the dots.
                const rs = s.r * nodeScale + 2, rt = t.r * nodeScale + 2;
                if (len <= rs + rt)
                    continue;
                x0 += dx / len * rs; y0 += dy / len * rs;
                x1 -= dx / len * rt; y1 -= dy / len * rt;
                ctx.globalAlpha = on ? 0.95 * Math.max(a, fileFade) : 0.55 * a;
                ctx.strokeStyle = on ? accent : lineColor;
                if (l.action === "read") {
                    ctx.lineWidth = 1;
                    dashed(ctx, x0, y0, x1, y1, 3, 4);
                } else {
                    ctx.lineWidth = l.action === "create" ? 2.6 : 1.3;
                    ctx.beginPath();
                    ctx.moveTo(x0, y0);
                    ctx.lineTo(x1, y1);
                    ctx.stroke();
                }
            }

            // Folder bubbles: a soft disc in the folder's colour, bigger for
            // more files, with a light ring when something in it changed. The
            // label beside it gives the name and counts in words.
            const bubbles = [];
            if (far > 0.01) {
                ctx.textAlign = "center";
                ctx.textBaseline = "middle";
                for (const g in folders) {
                    const f = folders[g];
                    const x = sx(f.x), y = sy(f.y);
                    const a = far * f.lit * f.ap;
                    const color = String(view.groupColor(g));
                    ctx.globalAlpha = a * 0.35;
                    ctx.fillStyle = color;
                    ctx.beginPath();
                    ctx.arc(x, y, f.r, 0, Math.PI * 2);
                    ctx.fill();
                    ctx.globalAlpha = a;
                    ctx.strokeStyle = f.edited > 0 ? String(Style.text) : color;
                    ctx.lineWidth = f.edited > 0 ? 1.6 : 1;
                    ctx.beginPath();
                    ctx.arc(x, y, f.r, 0, Math.PI * 2);
                    ctx.stroke();
                    bubbles.push({ group: g, x: x, y: y, r: f.r, count: f.count, edited: f.edited, a: a });
                }
            }
            // Nodes. Files Claude touched long ago in the chat fade back, so
            // where it worked lately stands out.
            const selected = view.selectedId;
            let firstT = Infinity, lastT = -Infinity;
            for (const n of sim.nodes) {
                if (n.kind === "file" && n.data.timeMs > 0) {
                    firstT = Math.min(firstT, n.data.timeMs);
                    lastT = Math.max(lastT, n.data.timeMs);
                }
            }
            const recency = n => n.kind !== "file" || !(lastT > firstT) ? 1
                               : 0.45 + 0.55 * (n.data.timeMs - firstT) / (lastT - firstT);
            for (const n of sim.nodes) {
                const ap = appear(n, now);
                const a = n.lit * ap * (n.kind === "file" ? fileFade * recency(n) : 1);
                if (a < 0.02)
                    continue;
                const r = n.r * nodeScale * (0.4 + 0.6 * ap);
                const x = sx(n.x), y = sy(n.y);
                if (x < -40 || y < -40 || x > width + 40 || y > height + 40)
                    continue;
                ctx.globalAlpha = a;
                if (n.kind === "turn") {
                    ctx.fillStyle = accent;
                    ctx.beginPath();
                    ctx.roundedRect(x - r, y - r, 2 * r, 2 * r, Math.min(4, r / 2.5), Math.min(4, r / 2.5));
                    ctx.fill();
                    if (r >= 7) {
                        ctx.fillStyle = String(theme.accentForeground);
                        ctx.font = font(Math.max(9, Math.round(r * 1.05)), "bold");
                        ctx.textAlign = "center";
                        ctx.textBaseline = "middle";
                        ctx.fillText(n.data.turn.toLocaleString(Qt.locale(), 'f', 0), x, y + 0.5);
                    }
                } else {
                    ctx.fillStyle = String(view.groupColor(n.data.group));
                    ctx.beginPath();
                    ctx.arc(x, y, r, 0, Math.PI * 2);
                    ctx.fill();
                    // Changed files wear a ring; read-only files don't. The
                    // ring is in the accent while git still shows the change,
                    // faint once it is committed, and heavier for a file
                    // edited three times or more.
                    if (n.data.edits > 0) {
                        const open = !!view.uncommitted[n.data.path];
                        ctx.strokeStyle = open ? accent : String(Style.faint);
                        ctx.globalAlpha = a * (open ? 1 : 0.6);
                        ctx.lineWidth = n.data.edits >= 3 ? 2.6 : 1.4;
                        ctx.beginPath();
                        ctx.arc(x, y, r + 3, 0, Math.PI * 2);
                        ctx.stroke();
                    }
                }
                if (n.id === selected) {
                    ctx.globalAlpha = 1;
                    ctx.strokeStyle = accent;
                    ctx.lineWidth = 2;
                    ctx.beginPath();
                    if (n.kind === "turn")
                        ctx.roundedRect(x - r - 5, y - r - 5, 2 * r + 10, 2 * r + 10, 6, 6);
                    else
                        ctx.arc(x, y, r + 7, 0, Math.PI * 2);
                    ctx.stroke();
                }
            }

            view.clusters = far > 0.5 ? bubbles : [];

            // Labels: the focused ones first, then prompts, then the busiest
            // files. Each tries right, left, below and above its node, and is
            // left out rather than drawn over a node, a word or another label.
            const labelPx = Style.small;
            const lit = view.litSet();
            const fade = Math.max(0, Math.min(1, (z - 0.42) / 0.18));
            const bg = String(Style.graphBg);
            const lh = labelPx + 6;
            const padX = 5;
            const placed = [];
            let widest = 0;
            // Labels stay inside the view: a spot that would run past an edge
            // is skipped, and the last resort is nudged back in.
            const edge = 4;
            const inside = box => box.x >= edge && box.x + box.w <= width - edge && box.y >= 0 && box.y + box.h <= height;
            const nudge = box => ({
                x: Math.max(edge, Math.min(width - edge - box.w, box.x)),
                y: Math.max(0, Math.min(height - box.h, box.y)),
                w: box.w, h: box.h
            });
            // A soft dark pill under each label, so it reads over lines and dots.
            const pill = (box, alpha) => {
                ctx.globalAlpha = alpha * 0.85;
                ctx.fillStyle = bg;
                ctx.beginPath();
                ctx.roundedRect(box.x, box.y, box.w, box.h, 4, 4);
                ctx.fill();
                ctx.globalAlpha = alpha;
            };
            for (const n of sim.nodes) {
                if (n.kind === "file" && far > 0.5)
                    continue;
                const r = n.r * nodeScale + (n.kind === "file" && n.data.edits > 0 ? 4 : 1);
                placed.push({ x: sx(n.x) - r, y: sy(n.y) - r, w: 2 * r, h: 2 * r });
            }
            for (const b of bubbles)
                placed.push({ x: b.x - b.r, y: b.y - b.r, w: 2 * b.r, h: 2 * b.r });
            // "src/ui · 4 files, 2 changed" under each folder bubble.
            ctx.textAlign = "left";
            ctx.textBaseline = "middle";
            for (const b of bubbles) {
                const text = b.edited > 0
                    ? qsTr("%1 · %2, %3 changed").arg(view.groupName(b.group)).arg(qsTr("%n files", "", b.count)).arg(b.edited)
                    : qsTr("%1 · %2").arg(view.groupName(b.group)).arg(qsTr("%n files", "", b.count));
                ctx.font = font(labelPx, "normal");
                const w = ctx.measureText(text).width + 2 * padX;
                for (const s of [{ x: b.x - w / 2, y: b.y + b.r + 2 }, { x: b.x - w / 2, y: b.y - b.r - lh - 2 },
                                 { x: b.x + b.r + 3, y: b.y - lh / 2 }, { x: b.x - b.r - w - 3, y: b.y - lh / 2 }]) {
                    const box = { x: s.x, y: s.y, w: w, h: lh };
                    if (inside(box) && !placed.some(p => Sim.overlaps(p, box))) {
                        placed.push(box);
                        pill(box, b.a);
                        ctx.fillStyle = String(Style.graphLabel);
                        ctx.fillText(text, box.x + padX, box.y + lh / 2);
                        break;
                    }
                }
            }

            // The focused node's links say what each one was, in a word near
            // the middle of the line, nudged along it to stay clear.
            // Placed after the lit nodes' labels, so names win over words.
            const words = [];
            let wordsPlaced = false;
            const placeWords = () => {
                if (wordsPlaced || !focus)
                    return;
                wordsPlaced = true;

                ctx.font = font(labelPx - 1, "normal");
                for (const l of sim.links) {
                    if (l.source.id !== focus && l.target.id !== focus)
                        continue;
                    const word = l.action === "read" ? qsTr("read") : l.action === "create" ? qsTr("created") : qsTr("edited");
                    const text = l.count > 1 ? qsTr("%1 ×%2").arg(word).arg(l.count) : word;
                    const ww = ctx.measureText(text).width + 8;
                    const wh = lh - 2;
                    const x0 = sx(l.source.x), y0 = sy(l.source.y), x1 = sx(l.target.x), y1 = sy(l.target.y);
                    const len = Math.hypot(x1 - x0, y1 - y0) || 1;
                    // Beside the line, not on it: offset across the line by
                    // half the word's size, on whichever side is free.
                    const nx = -(y1 - y0) / len, ny = (x1 - x0) / len;
                    const off = Math.abs(nx) * (ww / 2) + Math.abs(ny) * (wh / 2) + 3;
                    let done = false;
                    for (const t of [0.5, 0.62, 0.38, 0.72, 0.28]) {
                        for (const side of [1, -1]) {
                            const mx = x0 + (x1 - x0) * t + nx * side * off, my = y0 + (y1 - y0) * t + ny * side * off;
                            const box = { x: mx - ww / 2, y: my - wh / 2, w: ww, h: wh };
                            if (!placed.some(p => Sim.overlaps(p, box))) {
                                placed.push(box);
                                words.push({ text: text, x: mx, y: my, box: box });
                                done = true;
                                break;
                            }
                        }
                        if (done)
                            break;
                    }
                }
            };

            const order = sim.nodes.slice().sort((p, q) => {
                const pf = (p.id === focus ? 4 : 0) + (lit && lit[p.id] ? 2 : 0) + (p.kind === "turn" ? 1 : 0);
                const qf = (q.id === focus ? 4 : 0) + (lit && lit[q.id] ? 2 : 0) + (q.kind === "turn" ? 1 : 0);
                return qf - pf || (q.data.weight || 0) - (p.data.weight || 0);
            });
            ctx.textBaseline = "middle";
            ctx.textAlign = "left";
            ctx.lineJoin = "round";
            for (const n of order) {
                const inFocus = lit && lit[n.id];
                if (!inFocus)
                    placeWords();
                // Mid level: files only read, not changed, stay unnamed until
                // you zoom in, so the names that matter have room.
                const quiet = n.kind === "file" && !(n.data.edits > 0) ? near : 1;
                const la = (inFocus ? 1 : fade * quiet * (lit ? 0.25 : 1)) * appear(n, now)
                           * (n.kind === "file" ? fileFade : 1);
                if (la < 0.05)
                    continue;
                const x = sx(n.x), y = sy(n.y);
                if (x < -100 || y < -20 || x > width + 20 || y > height + 20)
                    continue;
                const strong = n.id === selected;
                ctx.font = font(labelPx, "normal");
                // Near level: how often a file was edited, beside its name.
                const text = n.kind === "turn" ? qsTr("Turn %1").arg(n.data.turn)
                           : near > 0.5 && n.data.edits > 1 ? qsTr("%1 ×%2").arg(n.data.label).arg(n.data.edits)
                           : n.data.label;
                const tw = ctx.measureText(text).width;
                const newTag = n.kind === "file" && n.data.created;
                ctx.font = font(labelPx - 2, "bold");
                const tagW = newTag ? ctx.measureText(qsTr("new")).width + 10 : 0;
                const w = tw + 2 * padX + (newTag ? tagW + 4 : 0);
                widest = Math.max(widest, w);
                const r = n.r * nodeScale + (n.kind === "file" && n.data.edits > 0 ? 4 : 0) + (n.id === selected ? 9 : 5);
                const spots = [
                    { x: x + r - 2, y: y - lh / 2 },
                    { x: x - r - w + 2, y: y - lh / 2 },
                    { x: x - w / 2, y: y + r - 2 },
                    { x: x - w / 2, y: y - r - lh + 2 }
                ];
                let spot = null;
                for (const s of spots) {
                    const box = { x: s.x, y: s.y, w: w, h: lh };
                    if (inside(box) && !placed.some(p => Sim.overlaps(p, box))) {
                        spot = box;
                        break;
                    }
                }
                if (!spot) {
                    if (!strong && !inFocus)
                        continue;
                    // Beside the node, on the side with more room, pushed
                    // inside the view.
                    const s = x + r + w <= width - edge || x - r - w < edge && width - x > x ? spots[0] : spots[1];
                    spot = nudge({ x: s.x, y: s.y, w: w, h: lh });
                }
                placed.push(spot);
                pill(spot, la);
                ctx.font = font(labelPx, "normal");
                ctx.fillStyle = String(strong || inFocus ? Style.text : n.kind === "turn" ? Style.dim : Style.graphLabel);
                ctx.fillText(text, spot.x + padX, spot.y + lh / 2);
                if (newTag) {
                    const tx = spot.x + padX + tw + 4;
                    ctx.fillStyle = String(Style.tint(Style.addedBar, 0.22));
                    ctx.beginPath();
                    ctx.roundedRect(tx, spot.y + 3, tagW, lh - 6, 3, 3);
                    ctx.fill();
                    ctx.fillStyle = String(Style.addedBar);
                    ctx.font = font(labelPx - 2, "bold");
                    ctx.fillText(qsTr("new"), tx + 5, spot.y + lh / 2);
                }
            }

            placeWords();
            if (widest > view.labelRoom + 4)
                view.labelRoom = widest;
            ctx.globalAlpha = 1;
            ctx.font = font(labelPx - 1, "normal");
            ctx.textAlign = "center";
            for (const wd of words) {
                pill(wd.box, 1);
                ctx.fillStyle = String(Style.dim);
                ctx.fillText(wd.text, wd.x, wd.y);
            }
            ctx.globalAlpha = 1;
            view.frame++;
        }
    }

    // A soft pulse on whatever Claude is working on right now.
    Repeater {
        model: view.activeIds
        delegate: Item {
            id: pulse
            required property string modelData
            readonly property var node: { view.frame; return view.sim.byId[modelData] || null }
            readonly property real size: node ? node.r * Math.pow(view.zoom, 0.75) * 2 + 10 : 0
            visible: node !== null
            x: node ? view.screenX(node) - size / 2 : 0
            y: node ? view.screenY(node) - size / 2 : 0
            width: size
            height: size
            Rectangle {
                id: glow
                anchors.centerIn: parent
                width: parent.width
                height: width
                radius: width / 2
                color: "transparent"
                border.width: 2
                border.color: theme.accent
                SequentialAnimation on scale {
                    loops: Animation.Infinite
                    running: pulse.visible
                    NumberAnimation { from: 1; to: 1.9; duration: 1400; easing.type: Easing.OutCubic }
                    PauseAnimation { duration: 300 }
                }
                SequentialAnimation on opacity {
                    loops: Animation.Infinite
                    running: pulse.visible
                    NumberAnimation { from: 0.8; to: 0; duration: 1400; easing.type: Easing.OutCubic }
                    PauseAnimation { duration: 300 }
                }
            }
        }
    }

    // ---- Mouse ------------------------------------------------------------

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        acceptedButtons: Qt.LeftButton
        property bool overCluster: false
        cursorShape: drag.node || view.hoverId || overCluster ? Qt.PointingHandCursor : pressed ? Qt.ClosedHandCursor : Qt.ArrowCursor

        QtObject {
            id: drag
            property var node: null
            property real px: 0
            property real py: 0
            property real camX: 0
            property real camY: 0
            property bool moved: false
        }

        function nodeAt(px, py) {
            const w = view.toWorld(px, py);
            const n = Sim.hit(view.sim, w.x, w.y, 6 / view.zoom);
            // Merged into a folder bubble, files can't be picked one by one.
            return n && n.kind === "file" && view.clusters.length ? null : n;
        }
        function clusterAt(px, py) {
            for (const c of view.clusters)
                if (Math.hypot(px - c.x, py - c.y) <= c.r + 4)
                    return c;
            return null;
        }

        onPressed: m => {
            view.forceActiveFocus();
            drag.px = m.x;
            drag.py = m.y;
            drag.camX = view.camX;
            drag.camY = view.camY;
            drag.moved = false;
            drag.node = nodeAt(m.x, m.y);
        }
        onPositionChanged: m => {
            if (!pressed) {
                const n = nodeAt(m.x, m.y);
                view.hoverId = n ? n.id : "";
                overCluster = !n && clusterAt(m.x, m.y) !== null;
                return;
            }
            if (!drag.moved && Math.abs(m.x - drag.px) + Math.abs(m.y - drag.py) < 5)
                return;
            drag.moved = true;
            if (drag.node) {
                const w = view.toWorld(m.x, m.y);
                drag.node.fx = w.x;
                drag.node.fy = w.y;
                view.sim.alphaTarget = 0.2;
                Sim.reheat(view.sim, 0.2);
                view.hoverId = drag.node.id;
            } else {
                view.autoFit = false;
                view.camX = drag.camX - (m.x - drag.px) / view.zoom;
                view.camY = drag.camY - (m.y - drag.py) / view.zoom;
            }
            view.wake();
        }
        onReleased: m => {
            if (drag.node) {
                drag.node.fx = null;
                drag.node.fy = null;
                view.sim.alphaTarget = 0;
            }
            if (!drag.moved) {
                const c = drag.node ? null : clusterAt(m.x, m.y);
                if (drag.node)
                    view.reveal(drag.node.id);
                else if (c)
                    view.diveInto(c);
                else
                    view.select("");
            }
            drag.node = null;
            view.wake();
        }
        onExited: view.hoverId = ""
        onWheel: w => {
            const d = w.pixelDelta.y !== 0 ? w.pixelDelta.y * 0.004 : w.angleDelta.y / 120 * 0.18;
            view.zoomAt(w.x, w.y, Math.exp(d));
        }
    }

    PinchHandler {
        target: null
        onScaleChanged: delta => view.zoomAt(centroid.position.x, centroid.position.y, delta)
    }

    // ---- Hover bubble: a little more about the node under the pointer ----

    Rectangle {
        id: bubble
        readonly property var node: view.hoverNode
        readonly property bool shown: node !== null && node.id !== view.selectedId && !mouse.pressed
        visible: opacity > 0
        opacity: shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 140 } }
        // Below and to the right of the pointer's node (above it in the
        // lower half), clear of the node's own label.
        readonly property real nodeR: node ? node.r * Math.pow(view.zoom, 0.75) : 0
        // The text wraps to whatever room the pane has, never past its edge.
        readonly property real textRoom: Math.max(Style.base * 6, Math.min(Style.base * 26, view.width - 2 * Style.gap - 2 * Style.pad))
        x: node ? Math.max(Style.gap, Math.min(view.width - width - Style.gap, view.screenX(node) + nodeR + 6)) : x
        y: node ? Math.max(Style.gap, Math.min(view.height - height - Style.gap,
                     view.screenY(node) > view.height * 0.6 ? view.screenY(node) - height - nodeR - 16
                                                            : view.screenY(node) + nodeR + 16)) : y
        width: bubbleCol.width + 2 * Style.pad
        height: bubbleCol.implicitHeight + 2 * Style.gap
        radius: Style.radius
        color: Style.raised
        border.color: Style.hairline

        Column {
            id: bubbleCol
            x: Style.pad
            y: Style.gap
            width: Math.min(bubble.textRoom, Math.max(bubbleTitle.implicitWidth, bubbleFacts.implicitWidth))
            spacing: 2
            Text {
                id: bubbleTitle
                width: parent.width
                text: !bubble.node ? "" : bubble.node.kind === "turn" ? qsTr("Turn %1 · your prompt").arg(bubble.node.data.turn)
                                                                     : bubble.node.data.label
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                color: Style.text
                font.family: Style.uiFont
                font.pixelSize: Style.small
                font.weight: Font.Medium
                font.letterSpacing: Style.letterSpacing
            }
            Text {
                id: bubbleFacts
                width: parent.width
                text: !bubble.node ? "" : bubble.node.kind === "turn" ? bubble.node.data.label
                      : view.fileFacts(bubble.node.data)
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                color: Style.dim
                font.family: Style.uiFont
                font.pixelSize: Style.small
                font.letterSpacing: Style.letterSpacing
            }
        }
    }

    // "Read 2 · Edited 1", with the folder in front when there is one.
    function fileFacts(d) {
        const parts = [];
        if (d.dir)
            parts.push(d.dir);
        parts.push(qsTr("Read %1").arg(d.reads));
        parts.push(d.created ? qsTr("Created") : qsTr("Edited %1").arg(d.edits));
        if (d.edits > 0)
            parts.push(view.uncommitted[d.path] ? qsTr("not committed yet") : qsTr("committed"));
        return parts.join(" · ");
    }

    // ---- Toolbar ----------------------------------------------------------

    RowLayout {
        id: toolbar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Style.gap
        anchors.leftMargin: Style.pad
        spacing: Style.gap

        Text {
            Layout.fillWidth: true
            visible: view.nodeCount > 0
            text: qsTr("%n prompts", "", view.turnCount) + "  ·  " + qsTr("%n files", "", view.fileCount)
            elide: Text.ElideRight
            color: Style.dim
            font.family: Style.uiFont
            font.pixelSize: Style.small
            font.letterSpacing: Style.letterSpacing
        }
        Item { Layout.fillWidth: true; visible: view.nodeCount === 0 }
        QuietButton {
            compact: true
            visible: view.nodeCount > 0
            text: qsTr("Fit")
            ToolTip.visible: hovered
            ToolTip.delay: 400
            ToolTip.text: qsTr("Show the whole graph")
            onClicked: view.fit()
        }
        QuietButton {
            compact: true
            text: view.big ? qsTr("Back") : qsTr("Big view")
            ToolTip.visible: hovered
            ToolTip.delay: 400
            ToolTip.text: view.big ? qsTr("Back to the normal layout (Esc)") : qsTr("Fill the window with the graph (G)")
            onClicked: view.bigRequested(!view.big)
        }
    }

    // ---- Legend: shapes, lines and folders in words -----------------------

    GraphLegend {
        id: legend
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: Style.gap
        visible: view.nodeCount > 0 && view.cardBottom === 0
        // Folded to a small chip in the side pane; open in big view.
        open: view.big ? saved.legendOpenBig : saved.legendOpen
        onOpenToggled: {
            if (view.big)
                saved.legendOpenBig = !saved.legendOpenBig;
            else
                saved.legendOpen = !saved.legendOpen;
        }
        groups: { view.frame; return view.sim.groups.slice() }
        colorFor: g => view.groupColor(g)
        nameFor: g => view.groupName(g)
        onGroupHovered: g => view.legendGroup = g
        maxWidth: Math.max(160, view.width - view.cardRoom - 2 * Style.gap)
    }

    // ---- Side card for the clicked node -----------------------------------

    GraphCard {
        id: card
        x: view.sheet ? Style.gap : view.width - width - Style.gap
        y: view.sheet ? view.height - height - Style.gap : toolbar.y + toolbar.height + Style.gap
        width: view.sheet ? view.width - 2 * Style.gap : Math.min(Style.base * 24, Math.max(Style.base * 16, view.width * 0.45))
        maxHeight: view.sheet ? Math.round(view.height * 0.42) : view.height - toolbar.height - 3 * Style.gap
        compact: view.sheet
        node: view.selectedNode
        links: { view.revision; return view.sim.links }
        revision: view.revision
        visible: node !== null
        onCloseRequested: view.select("")
        onNodeRequested: id => view.reveal(id)
        onShowChanges: path => view.showChanges(path)
        onShowInChat: row => view.showInChat(row)
    }

    // ---- Nothing yet ------------------------------------------------------

    BodyText {
        anchors.centerIn: parent
        width: Math.min(parent.width - 2 * Style.pad, Style.base * 28)
        horizontalAlignment: Text.AlignHCenter
        color: Style.dim
        visible: view.nodeCount === 0
        text: transcript.file === "" ? qsTr("Pick a chat to see what Claude worked on.")
                                     : qsTr("Nothing to draw yet. Files show up here when Claude reads or changes them.")
    }
}
