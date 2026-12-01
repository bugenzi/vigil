.pragma library

// The graph's soft physics, in plain JS so the view only draws. Modelled on
// d3-force: nodes push each other apart, links pull like springs, a gentle
// pull to the middle keeps the picture together, and "alpha" cools a little
// every step so the layout settles and the timer can stop.

var CHARGE = 260;          // how hard nodes push apart
var MAX_PUSH = 420;        // nodes further apart than this ignore each other
var GRAVITY = 0.045;       // pull towards the middle
var VELOCITY_DECAY = 0.42; // friction
var ALPHA_DECAY = 0.0228;  // about 300 steps from hot to settled
var ALPHA_MIN = 0.004;

function create() {
    return { nodes: [], links: [], spine: [], byId: {}, alpha: 1, alphaTarget: 0, seed: 7, groups: [] };
}

// Small seeded random, so the same chat lays out the same way each time.
function rand(sim) {
    sim.seed = (sim.seed * 16807) % 2147483647;
    return (sim.seed - 1) / 2147483646;
}

// Size of a node in world units, from its weight (links touching it), on a
// square-root scale so busy files stand out without swallowing the rest.
function radiusFor(n) {
    var w = Math.max(1, n.weight || 1);
    if (n.kind === "turn")
        return Math.max(10, Math.min(16, 8.5 + 1.6 * Math.sqrt(w)));
    return Math.max(4.5, Math.min(13, 3 + 2.1 * Math.sqrt(w)));
}

// Merges a fresh snapshot from the transcript into the running simulation:
// known nodes keep their place, new ones start beside a neighbour and fade
// in, and the layout re-warms just enough to make room for them.
// Returns how many nodes were added.
function sync(sim, nodesIn, linksIn, now) {
    var fresh = sim.nodes.length === 0;
    var seen = {};
    var added = [];
    var next = [];
    for (var i = 0; i < nodesIn.length; ++i) {
        var d = nodesIn[i];
        seen[d.id] = true;
        var n = sim.byId[d.id];
        if (!n) {
            n = { id: d.id, x: NaN, y: NaN, vx: 0, vy: 0, fx: null, fy: null, born: fresh ? now - 1000 : now, lit: 1 };
            sim.byId[d.id] = n;
            added.push(n);
        }
        n.data = d;
        n.kind = d.kind;
        n.r = radiusFor(d);
        next.push(n);
    }
    for (var id in sim.byId)
        if (!seen[id])
            delete sim.byId[id];
    sim.nodes = next;

    sim.links = [];
    var degree = {};
    for (var j = 0; j < linksIn.length; ++j) {
        var l = linksIn[j];
        var s = sim.byId[l.from], t = sim.byId[l.to];
        if (!s || !t)
            continue;
        sim.links.push({ source: s, target: t, action: l.action, count: l.count || 1 });
        degree[s.id] = (degree[s.id] || 0) + 1;
        degree[t.id] = (degree[t.id] || 0) + 1;
    }
    // Turns are joined in order by a soft invisible spring, so the story of
    // the chat reads as a loose path instead of a random scatter.
    sim.spine = [];
    var prev = null;
    for (var k = 0; k < sim.nodes.length; ++k) {
        if (sim.nodes[k].kind !== "turn")
            continue;
        if (prev)
            sim.spine.push({ source: prev, target: sim.nodes[k] });
        prev = sim.nodes[k];
    }
    for (var m = 0; m < sim.links.length; ++m) {
        var lk = sim.links[m];
        var ds = degree[lk.source.id] || 1, dt = degree[lk.target.id] || 1;
        lk.bias = ds / (ds + dt);
        lk.strength = 1 / Math.min(ds, dt);
    }

    // Groups (folders) in first-seen order, so colours stay put.
    for (var g = 0; g < sim.nodes.length; ++g) {
        var nd = sim.nodes[g];
        if (nd.kind === "file" && sim.groups.indexOf(nd.data.group) < 0)
            sim.groups.push(nd.data.group);
    }

    // Place the newcomers: beside a linked node that already has a place,
    // else on a sunflower spiral around the middle.
    for (var a = 0; a < added.length; ++a) {
        var nn = added[a];
        var anchor = null;
        for (var b = 0; b < sim.links.length && !anchor; ++b) {
            var lb = sim.links[b];
            if (lb.source === nn && !isNaN(lb.target.x))
                anchor = lb.target;
            else if (lb.target === nn && !isNaN(lb.source.x))
                anchor = lb.source;
        }
        if (anchor) {
            var ang = rand(sim) * Math.PI * 2;
            nn.x = anchor.x + Math.cos(ang) * 40;
            nn.y = anchor.y + Math.sin(ang) * 40;
        } else {
            var idx = sim.nodes.indexOf(nn);
            var rad = 14 * Math.sqrt(0.5 + idx), turn = idx * Math.PI * (3 - Math.sqrt(5));
            nn.x = rad * Math.cos(turn);
            nn.y = rad * Math.sin(turn);
        }
    }
    if (fresh)
        sim.alpha = 1;
    else if (added.length > 0)
        sim.alpha = Math.max(sim.alpha, 0.35);
    return added.length;
}

function settled(sim) {
    return sim.alpha < ALPHA_MIN && sim.alphaTarget === 0;
}

function reheat(sim, a) {
    sim.alpha = Math.max(sim.alpha, a);
}

// One step of the simulation.
function tick(sim) {
    var nodes = sim.nodes, n = nodes.length;
    sim.alpha += (sim.alphaTarget - sim.alpha) * ALPHA_DECAY;
    var alpha = sim.alpha;
    if (n === 0)
        return;

    // Links: springs towards a rest length, stronger for small nodes.
    for (var i = 0; i < sim.links.length; ++i) {
        var l = sim.links[i], s = l.source, t = l.target;
        var dx = t.x + t.vx - s.x - s.vx, dy = t.y + t.vy - s.y - s.vy;
        var dist = Math.sqrt(dx * dx + dy * dy) || 1;
        var rest = (l.action === "read" ? 70 : 58) + s.r + t.r;
        var k = (dist - rest) / dist * alpha * l.strength * 0.7;
        dx *= k; dy *= k;
        t.vx -= dx * l.bias; t.vy -= dy * l.bias;
        s.vx += dx * (1 - l.bias); s.vy += dy * (1 - l.bias);
    }
    for (var sp = 0; sp < sim.spine.length; ++sp) {
        var q = sim.spine[sp], qs = q.source, qt = q.target;
        var qx = qt.x - qs.x, qy = qt.y - qs.y;
        var qd = Math.sqrt(qx * qx + qy * qy) || 1;
        var qk = (qd - 150) / qd * alpha * 0.06;
        qx *= qk; qy *= qk;
        qt.vx -= qx * 0.5; qt.vy -= qy * 0.5;
        qs.vx += qx * 0.5; qs.vy += qy * 0.5;
    }

    // Every pair pushes apart, and overlapping pairs are nudged out of each
    // other. O(n²) is fine for a few hundred nodes.
    var maxD2 = MAX_PUSH * MAX_PUSH;
    for (var a = 0; a < n; ++a) {
        var na = nodes[a];
        for (var b = a + 1; b < n; ++b) {
            var nb = nodes[b];
            var x = nb.x - na.x, y = nb.y - na.y;
            var d2 = x * x + y * y;
            if (d2 > maxD2)
                continue;
            if (d2 < 1) {
                x = (rand(sim) - 0.5) * 2; y = (rand(sim) - 0.5) * 2;
                d2 = x * x + y * y + 1;
            }
            var f = CHARGE * alpha / d2;
            na.vx -= x * f; na.vy -= y * f;
            nb.vx += x * f; nb.vy += y * f;
            var minD = na.r + nb.r + 8;
            if (d2 < minD * minD) {
                var d = Math.sqrt(d2);
                var push = (minD - d) / d * 0.25;
                na.vx -= x * push; na.vy -= y * push;
                nb.vx += x * push; nb.vy += y * push;
            }
        }
    }

    for (var c = 0; c < n; ++c) {
        var nc = nodes[c];
        nc.vx -= nc.x * GRAVITY * alpha;
        nc.vy -= nc.y * GRAVITY * alpha;
        if (nc.fx !== null) {
            nc.x = nc.fx; nc.y = nc.fy; nc.vx = 0; nc.vy = 0;
            continue;
        }
        nc.vx *= 1 - VELOCITY_DECAY;
        nc.vy *= 1 - VELOCITY_DECAY;
        nc.x += nc.vx;
        nc.y += nc.vy;
    }
}

// The box around every node, in world units.
function bounds(sim) {
    if (sim.nodes.length === 0)
        return { x: -1, y: -1, w: 2, h: 2 };
    var x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity;
    for (var i = 0; i < sim.nodes.length; ++i) {
        var n = sim.nodes[i];
        x0 = Math.min(x0, n.x - n.r); y0 = Math.min(y0, n.y - n.r);
        x1 = Math.max(x1, n.x + n.r); y1 = Math.max(y1, n.y + n.r);
    }
    return { x: x0, y: y0, w: x1 - x0, h: y1 - y0 };
}

// The node under a world point, or null. `slop` widens small targets.
function hit(sim, wx, wy, slop) {
    var best = null, bestD = Infinity;
    for (var i = sim.nodes.length - 1; i >= 0; --i) {
        var n = sim.nodes[i];
        var dx = n.x - wx, dy = n.y - wy;
        var d = Math.sqrt(dx * dx + dy * dy);
        if (d <= n.r + slop && d < bestD) {
            best = n;
            bestD = d;
        }
    }
    return best;
}

// The node and its direct neighbours, as a set of ids.
function neighbours(sim, id) {
    var set = {};
    if (!id)
        return null;
    set[id] = true;
    for (var i = 0; i < sim.links.length; ++i) {
        var l = sim.links[i];
        if (l.source.id === id)
            set[l.target.id] = true;
        else if (l.target.id === id)
            set[l.source.id] = true;
    }
    return set;
}

// Rectangles overlap (with a little air).
function overlaps(a, b) {
    return a.x < b.x + b.w + 3 && b.x < a.x + a.w + 3 && a.y < b.y + b.h + 1 && b.y < a.y + a.h + 1;
}
