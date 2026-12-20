#pragma once

#include <QHash>
#include <QJsonObject>
#include <QSet>
#include <QString>
#include <QStringList>

// What a Claude Code chat is doing right now, read from the end of its log
// (and, when Claude Code keeps one, the record of the process that has it
// open). The same rules as vigil-bar's status.py, so the bar and the app
// always agree.
namespace Activity {

// What the end of a log says, before the clock is taken into account.
struct Tail {
    // The last real message: "end_turn" (Claude finished), "tool_use"
    // (Claude asked to run tools), "assistant" (Claude mid-reply), "user"
    // (you, or a tool's answer), "interrupted", "continued" (the chat moved
    // to a new log), or "" when there is none.
    QString last;
    QSet<QString> pendingTools;  // tools named in a last "tool_use"
    QString mode;                // the newest permission mode, or ""
    QString said;                // the last thing Claude wrote, one line
    QString asked;               // the last thing you typed, one line
    QString doing;               // the step in progress: "Editing app.ts"
    // The last few steps, oldest first, in the same plain words, for the
    // board's live strip. Each is "<tool_use id>\t<words>", so a step can
    // be told apart from an identical one before it.
    QStringList recent;
};

// Reads the last `bytes` of a log.
Tail readTail(const QString &path, qint64 bytes = 256 * 1024);
// Same, from lines already in memory (tests).
Tail parse(const QByteArray &data);

// "working", "waiting" (asked to run a tool and nothing happened since,
// usually a permission prompt), "done" (finished its turn) or "idle"
// (stopped, interrupted, or long quiet). `ageSecs` is how long ago the log
// was last written.
QString guess(const Tail &tail, qint64 ageSecs);

// A running claude process's own word, from ~/.claude/sessions.
struct Live {
    QString status;      // "busy", "waiting", "idle", …
    QString waitingFor;  // what it waits on, when it says
    qint64 pid = 0;      // the claude process, to find its terminal window
};
// Live processes by session id, or `ok` false when the folder doesn't
// exist (older Claude Code), so callers fall back to guessing.
QHash<QString, Live> liveSessions(const QString &dir, bool *ok);

// The state, given what the process (if any) says. `known` is false when
// there are no records at all; then the guess stands.
QString settle(const QString &guess, const Live *live, bool known);

// A tool call in plain words: "Editing app.ts", "Running npm test".
QString describeStep(const QString &tool, const QJsonObject &input);

// Text squeezed onto one line and cut to `limit` characters.
QString oneLine(const QString &text, int limit);

} // namespace Activity
