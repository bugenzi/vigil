import QtQuick

// Text that prints itself: when `value` changes, each letter starts as a
// dither block and settles into place, left to right, in a few quick steps.
Text {
    id: decode
    property string value: ""
    property int tick: 0
    readonly property int steps: 8
    readonly property string blocks: "░▒▓█"

    text: value

    onValueChanged: {
        tick = 0;
        settle.restart();
    }

    Timer {
        id: settle
        interval: 35
        repeat: true
        onTriggered: {
            decode.tick += 1;
            if (decode.tick >= decode.steps) {
                stop();
                decode.text = decode.value;
                return;
            }
            // Letters left of the front are final; the rest are ink.
            const v = decode.value;
            const front = Math.floor(v.length * decode.tick / decode.steps);
            let out = v.slice(0, front);
            for (let i = front; i < v.length; ++i)
                out += v[i] === " " ? " " : decode.blocks[(i + decode.tick) % decode.blocks.length];
            decode.text = out;
        }
    }
}
