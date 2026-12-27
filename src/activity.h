#pragma once

#include <QHash>
#include <QJsonObject>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QVariantMap>
#include <functional>

// What a Claude Code chat is doing right now, read from the end of its log
// (and, when Claude Code keeps one, the record of the process that has it
// open). The same rules as vigil-bar's status.py, so the bar and the app
// always agree.
namespace Activity {

// One tool call, as much as "What changed" needs.
struct Step {
    QString tool;      // "Edit", "Write", "Bash", …
    QString path;      // file tools: the absolute path
    QString command;   // Bash: the command
    int added = 0;     // file tools: lines added and removed
    int removed = 0;
    bool done = false; // its result came back
    bool isError = false;
    QString result;    // the result text (Bash: for test counts)
};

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
    // The tool of each of those steps ("Bash", "Edit"), in the same order,
    // so each can show in its kind's colour.
    QStringList recentTools;
    // Every tool call since your last prompt, oldest first, with results.
    QList<Step> turn;
    // Up to three local pictures from this turn, oldest first: ones Claude
    // read (its screenshots) or named in its words or a command's output.
    QStringList images;
    // The newest file a step in this turn read or changed (absolute), for
    // the map's marker; "" when it hasn't touched one yet.
    QString lastPath;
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
    // Vigil started this process itself (`claude -p`). False means it runs
    // somewhere else, usually a terminal, and Vigil must never start a
    // second copy of the chat beside it.
    bool ours = false;
};
// Live processes by session id, or `ok` false when the folder doesn't
// exist (older Claude Code), so callers fall back to guessing. `isOurs`
// says whether a pid is one Vigil started. When two processes have the same
// chat open, the one Vigil didn't start wins, with the busier status.
QHash<QString, Live> liveSessions(const QString &dir, bool *ok, const std::function<bool(qint64)> &isOurs = {});

// A process's parent, read from /proc, or 0.
qint64 parentPid(qint64 pid);
// True when `pid` is `ancestor` or runs under it; `parentOf` reads a
// process's parent. Used to tell Vigil's own claude processes apart.
bool runsUnder(qint64 pid, qint64 ancestor, const std::function<qint64(qint64)> &parentOf);

// The state, given what the process (if any) says. `known` is false when
// there are no records at all; then the guess stands.
QString settle(const QString &guess, const Live *live, bool known);

// ---- What changed in a turn ---------------------------------------------
// A Step from a tool_use block's name and input (no result yet).
Step stepFrom(const QString &tool, const QJsonObject &input);
// Lines added and removed going from `before` to `after`, not counting
// lines both start or end with.
void countLines(const QString &before, const QString &after, int *added, int *removed);
// True for a command that runs tests: npm test, pytest, cargo test, …
bool isTestCommand(const QString &command);
// A turn's steps, summed up for people:
//   files  [{path, name, added, removed, created, failed}] in first-touch order
//   tests  [{command, passed (bool), counts ("40 passed, 2 failed" or "")}]
//   words  one or two plain sentences, or "" when nothing changed and no
//          tests ran: "Changed 2 files (+5 −1). Tests passed (42 passed)."
QVariantMap summarize(const QList<Step> &steps);

// A tool call in plain words: "Editing app.ts", "Running npm test".
QString describeStep(const QString &tool, const QJsonObject &input);

// Text squeezed onto one line and cut to `limit` characters.
QString oneLine(const QString &text, int limit);

} // namespace Activity
