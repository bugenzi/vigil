import QtQuick

// Claude at work, drawn like a needle inking a small geometric tattoo.
// At rest it is the diamond that marks Claude's replies. While Claude
// works, a second square is inked over a faint stencil, making an eight
// point star; the star turns one notch, like a gear, and the old square
// is lifted away, leaving a diamond again, and the next pass begins.
Item {
    id: ink
    property bool running: true
    property real size: Math.round(Style.base * 0.95)
    property color color: theme.accent
    // Seconds into the current pass.
    property real t: 0
    readonly property real pass: 2.4

    implicitWidth: Math.round(size * 1.4)
    implicitHeight: Math.round(size * 1.4)

    onRunningChanged: {
        t = 0;
        canvas.requestPaint();
    }
    onColorChanged: canvas.requestPaint()

    Canvas {
        id: canvas
        anchors.centerIn: parent
        width: Math.ceil(ink.size) + 4
        height: width

        function ease(x) {
            const v = Math.max(0, Math.min(1, x));
            return v < 0.5 ? 4 * v * v * v : 1 - Math.pow(-2 * v + 2, 3) / 2;
        }
        // The part of a square's outline from `from` to `to` (0..1 of the
        // way round), starting at its corner `start` degrees from the right.
        function trace(ctx, cx, cy, r, start, from, to) {
            if (to <= from)
                return;
            const corner = k => {
                const a = (start + 90 * k) * Math.PI / 180;
                return [cx + r * Math.cos(a), cy + r * Math.sin(a)];
            };
            const at = s => {
                const k = Math.min(3, Math.floor(s));
                const p = corner(k), q = corner(k + 1), f = s - k;
                return [p[0] + (q[0] - p[0]) * f, p[1] + (q[1] - p[1]) * f];
            };
            const a = from * 4, b = to * 4;
            ctx.beginPath();
            let p = at(a);
            ctx.moveTo(p[0], p[1]);
            for (let k = Math.floor(a) + 1; k < b; ++k) {
                p = corner(k);
                ctx.lineTo(p[0], p[1]);
            }
            p = at(b);
            ctx.lineTo(p[0], p[1]);
            ctx.stroke();
        }

        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            const cx = width / 2, cy = height / 2, r = ink.size / 2;
            ctx.strokeStyle = String(ink.color);
            ctx.fillStyle = String(ink.color);
            ctx.lineWidth = 1;
            ctx.lineJoin = "miter";

            if (!ink.running) {
                trace(ctx, cx, cy, r, -90, 0, 1);
                return;
            }
            // 0.0-0.7 ink the new square, 0.7-1.1 hold, 1.1-1.6 turn a
            // notch, 1.6-2.3 lift the old square away, then rest.
            const t = ink.t;
            const drawn = ease(t / 0.7);
            const turn = 45 * ease((t - 1.1) / 0.5);
            const lifted = ease((t - 1.6) / 0.7);
            const oldStart = -90 + turn, newStart = -45 + turn;

            // The stencil: where the ink is going, barely there.
            ctx.globalAlpha = 0.18;
            if (drawn < 1)
                trace(ctx, cx, cy, r, newStart, 0, 1);
            if (lifted > 0)
                trace(ctx, cx, cy, r, oldStart, 0, 1);

            ctx.globalAlpha = 1;
            trace(ctx, cx, cy, r, oldStart, lifted, 1);
            trace(ctx, cx, cy, r, newStart, 0, drawn);

            // A drop of ink at the centre while the star is whole.
            const dot = Math.sin(Math.PI * Math.max(0, Math.min(1, (t - 0.6) / 1.2)));
            if (dot > 0.01) {
                ctx.globalAlpha = dot;
                const d = Math.max(1.2, r * 0.16) * dot;
                ctx.beginPath();
                ctx.moveTo(cx, cy - d);
                ctx.lineTo(cx + d, cy);
                ctx.lineTo(cx, cy + d);
                ctx.lineTo(cx - d, cy);
                ctx.closePath();
                ctx.fill();
            }
        }
    }

    Timer {
        interval: 33
        repeat: true
        running: ink.running && ink.visible
        onTriggered: {
            ink.t = (ink.t + interval / 1000) % ink.pass;
            canvas.requestPaint();
        }
    }
}
