#include "activity.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QList>
#include <QRegularExpression>

#include <algorithm>

#include "images.h"

namespace Activity {

namespace {

constexpr qint64 kBusy = 90;     // a log written this recently, mid-turn, is working
constexpr qint64 kWait = 20;     // a tool call this old with no answer is waiting
constexpr qint64 kRecent = 6 * 3600;

const QSet<QString> &edits() {
    static const QSet<QString> e{"Edit", "MultiEdit", "Write", "NotebookEdit"};
    return e;
}

QString tr(const char *text) { return QCoreApplication::translate("Activity", text); }

QStringList textsOf(const QJsonValue &content) {
    if (content.isString())
        return {content.toString()};
    QStringList out;
    for (const QJsonValue &v : content.toArray()) {
        const QJsonObject b = v.toObject();
        if (b.value("type").toString() == "text")
            out << b.value("text").toString();
    }
    return out;
}

QString lastNonEmpty(const QStringList &parts) {
    for (auto it = parts.crbegin(); it != parts.crend(); ++it)
        if (!it->trimmed().isEmpty())
            return *it;
    return {};
}

} // namespace

// "Editing app.ts", "Running: npm test", in plain words.
QString describeStep(const QString &tool, const QJsonObject &input) {
    QString target;
    for (const char *key : {"file_path", "notebook_path", "command", "description", "pattern", "query", "url", "skill"}) {
        target = input.value(key).toString();
        if (!target.isEmpty())
            break;
    }
    if (edits().contains(tool) || tool == "Read")
        target = QFileInfo(target).fileName();
    target = oneLine(target, 70);
    if (edits().contains(tool))
        return tr("Editing %1").arg(target);
    if (tool == "Read")
        return tr("Reading %1").arg(target);
    if (tool == "Bash")
        return tr("Running %1").arg(target);
    if (tool == "Grep" || tool == "Glob")
        return tr("Searching for %1").arg(target);
    if (tool == "WebFetch" || tool == "WebSearch")
        return tr("Looking up %1").arg(target);
    if (tool == "Task" || tool == "Agent")
        return tr("A helper is on: %1").arg(target);
    if (tool == "Skill")
        return tr("Using the %1 skill").arg(target);
    if (tool == "TodoWrite")
        return tr("Updating its to-do list");
    if (tool == "AskUserQuestion")
        return tr("Asking you a question");
    if (tool == "ExitPlanMode")
        return tr("Showing you its plan");
    return target.isEmpty() ? tr("Using %1").arg(tool) : tr("Using %1 on %2").arg(tool, target);
}

// ---- What changed --------------------------------------------------------

namespace {
QString trn(const char *text, int n) { return QCoreApplication::translate("Activity", text, nullptr, n); }

QStringList linesOf(const QString &text) {
    if (text.isEmpty())
        return {};
    QStringList lines = text.split('\n');
    if (lines.last().isEmpty())
        lines.removeLast();  // a final newline ends a line, it doesn't add one
    return lines;
}
} // namespace

void countLines(const QString &before, const QString &after, int *added, int *removed) {
    const QStringList a = linesOf(before), b = linesOf(after);
    qsizetype start = 0, endA = a.size(), endB = b.size();
    while (start < endA && start < endB && a.at(start) == b.at(start))
        ++start;
    while (endA > start && endB > start && a.at(endA - 1) == b.at(endB - 1)) {
        --endA;
        --endB;
    }
    *added = int(endB - start);
    *removed = int(endA - start);
}

Step stepFrom(const QString &tool, const QJsonObject &input) {
    Step s;
    s.tool = tool;
    s.path = input.value("file_path").toString();
    if (s.path.isEmpty())
        s.path = input.value("notebook_path").toString();
    if (tool == "Bash")
        s.command = input.value("command").toString();
    if (tool == "Edit") {
        countLines(input.value("old_string").toString(), input.value("new_string").toString(), &s.added, &s.removed);
    } else if (tool == "MultiEdit") {
        for (const QJsonValue &e : input.value("edits").toArray()) {
            int add = 0, rem = 0;
            countLines(e.toObject().value("old_string").toString(), e.toObject().value("new_string").toString(), &add, &rem);
            s.added += add;
            s.removed += rem;
        }
    } else if (tool == "Write") {
        s.added = int(linesOf(input.value("content").toString()).size());
    } else if (tool == "NotebookEdit") {
        s.added = int(linesOf(input.value("new_source").toString()).size());
    }
    return s;
}

bool isTestCommand(const QString &command) {
    static const QRegularExpression test(
        "(^|[\\s;&|(/])("
        "(npm|yarn|pnpm|bun)( run)? test|npx (jest|vitest|playwright test|mocha)|jest|vitest|mocha|"
        "pytest|python3? -m (pytest|unittest)|tox|nox|"
        "cargo (test|nextest)|go test|ctest|make (test|check)|meson test|"
        "(bundle exec )?(rspec|rake test)|phpunit|dotnet test|mvn( -\\S+)* test|gradlew? test|"
        "mix test|swift test|deno test|zig build test|"
        "(bin|scripts?)/(run-)?tests?\\b"
        ")($|[\\s;&|)])");
    return test.match(command).hasMatch();
}

QVariantMap summarize(const QList<Step> &steps) {
    QStringList order;
    QHash<QString, QVariantMap> files;
    QVariantList tests;
    int added = 0, removed = 0;
    for (const Step &s : steps) {
        if (edits().contains(s.tool) && !s.path.isEmpty()) {
            if (s.done && s.isError) {
                // A change that failed changed nothing; it only counts as tried.
                if (files.contains(s.path))
                    files[s.path]["failed"] = files[s.path].value("failed").toInt() + 1;
                continue;
            }
            if (!files.contains(s.path)) {
                order << s.path;
                files.insert(s.path, {{"path", s.path}, {"name", QFileInfo(s.path).fileName()},
                                      {"added", 0}, {"removed", 0}, {"created", s.tool == "Write"}, {"failed", 0}});
            }
            QVariantMap &f = files[s.path];
            f["added"] = f.value("added").toInt() + s.added;
            f["removed"] = f.value("removed").toInt() + s.removed;
            added += s.added;
            removed += s.removed;
        } else if (s.tool == "Bash" && isTestCommand(s.command)) {
            // "42 passed", "2 failed", "3 failing": the runner's own counts.
            static const QRegularExpression count("(\\d+)\\s+(passed|failed|passing|failing|errors?)\\b");
            QStringList counts;
            QSet<QString> kinds;
            for (auto it = count.globalMatch(s.result); it.hasNext() && counts.size() < 3;) {
                const auto m = it.next();
                QString kind = m.captured(2);
                kind = kind == "passing" ? "passed" : kind == "failing" ? "failed" : kind;
                if (kinds.contains(kind))
                    continue;
                kinds.insert(kind);
                counts << m.captured(1) + " " + kind;
            }
            tests << QVariantMap{{"command", oneLine(s.command, 80)}, {"done", s.done},
                                 {"passed", s.done && !s.isError}, {"counts", counts.join(", ")}};
        }
    }
    QVariantList fileList;
    for (const QString &p : order)
        fileList << files.value(p);

    QStringList words;
    if (!order.isEmpty())
        words << trn("Changed %n files", int(order.size())) + QString(" (+%1 −%2).").arg(added).arg(removed);
    if (!tests.isEmpty()) {
        // The last run is the one that counts.
        const QVariantMap last = tests.last().toMap();
        const QString counts = last.value("counts").toString();
        QString line = !last.value("done").toBool() ? tr("Tests are still running")
                       : last.value("passed").toBool() ? tr("Tests passed") : tr("Tests failed");
        if (!counts.isEmpty() && last.value("done").toBool())
            line += " (" + counts + ")";
        words << line + ".";
    } else if (!order.isEmpty()) {
        words << tr("No tests were run.");
    }
    return {{"files", fileList}, {"tests", tests}, {"words", words.join(' ')}};
}

QString oneLine(const QString &text, int limit) {
    QString s = text;
    // Markdown marks read as noise on one line.
    static const QRegularExpression marks("(\\*\\*|__|`+|^#+\\s*)", QRegularExpression::MultilineOption);
    s.remove(marks);
    s = s.simplified();
    if (s.size() > limit)
        s = s.left(limit - 1).trimmed() + QStringLiteral("…");
    return s;
}

Tail parse(const QByteArray &data) {
    QList<QJsonObject> entries;
    for (const QByteArray &raw : data.split('\n')) {
        if (raw.trimmed().isEmpty())
            continue;
        const QJsonDocument doc = QJsonDocument::fromJson(raw);
        if (doc.isObject())
            entries << doc.object();
    }

    Tail tail;
    for (auto it = entries.crbegin(); it != entries.crend() && tail.mode.isEmpty(); ++it)
        if (it->value("type").toString() == "permission-mode")
            tail.mode = it->value("permissionMode").toString();

    // The last real message decides what the chat is doing.
    for (auto it = entries.crbegin(); it != entries.crend(); ++it) {
        const QJsonObject &o = *it;
        const QString type = o.value("type").toString();
        if (type == "continued-in") {
            tail.last = "continued";
            break;
        }
        if ((type != "user" && type != "assistant") || o.value("isMeta").toBool() || o.value("isSidechain").toBool())
            continue;
        const QJsonObject msg = o.value("message").toObject();
        if (type == "assistant") {
            const QString stop = msg.value("stop_reason").toString();
            if (stop == "end_turn") {
                tail.last = "end_turn";
            } else if (stop == "tool_use") {
                tail.last = "tool_use";
                for (const QJsonValue &v : msg.value("content").toArray()) {
                    const QJsonObject b = v.toObject();
                    if (b.value("type").toString() == "tool_use")
                        tail.pendingTools.insert(b.value("name").toString());
                }
            } else {
                tail.last = "assistant";
            }
        } else {
            tail.last = textsOf(msg.value("content")).join(' ').contains("[Request interrupted") ? "interrupted" : "user";
        }
        break;
    }

    // What Claude said last, and what you asked last.
    for (auto it = entries.crbegin(); it != entries.crend() && (tail.said.isEmpty() || tail.asked.isEmpty()); ++it) {
        const QJsonObject &o = *it;
        if (o.value("isSidechain").toBool() || o.value("isMeta").toBool())
            continue;
        const QString type = o.value("type").toString();
        const QJsonValue content = o.value("message").toObject().value("content");
        if (tail.said.isEmpty() && type == "assistant") {
            const QString text = lastNonEmpty(textsOf(content));
            if (!text.isEmpty())
                tail.said = oneLine(text, 240);
        }
        if (tail.asked.isEmpty() && type == "user") {
            QString text = lastNonEmpty(textsOf(content));
            static const QRegularExpression reminder("<system-reminder>.*?</system-reminder>",
                                                     QRegularExpression::DotMatchesEverythingOption);
            text.remove(reminder);
            if (!text.trimmed().isEmpty() && !text.trimmed().startsWith('<') && !text.contains("[Request interrupted"))
                tail.asked = oneLine(text, 160);
        }
    }

    // The last few steps, oldest first.
    for (auto it = entries.crbegin(); it != entries.crend() && tail.recent.size() < 6; ++it) {
        const QJsonObject &o = *it;
        if (o.value("isSidechain").toBool() || o.value("type").toString() != "assistant")
            continue;
        const QJsonArray blocks = o.value("message").toObject().value("content").toArray();
        for (qsizetype i = blocks.size() - 1; i >= 0 && tail.recent.size() < 6; --i) {
            const QJsonObject block = blocks.at(i).toObject();
            if (block.value("type").toString() != "tool_use")
                continue;
            tail.recent.prepend(block.value("id").toString() + '\t'
                                + describeStep(block.value("name").toString(), block.value("input").toObject()));
            tail.recentTools.prepend(block.value("name").toString());
        }
    }

    // The step in progress: the newest tool call with no answer yet.
    QSet<QString> answered;
    for (auto it = entries.crbegin(); it != entries.crend(); ++it) {
        const QJsonObject &o = *it;
        if (o.value("isSidechain").toBool())
            continue;
        const QString type = o.value("type").toString();
        const QJsonValue content = o.value("message").toObject().value("content");
        if (type == "user") {
            for (const QJsonValue &v : content.toArray()) {
                const QJsonObject b = v.toObject();
                if (b.value("type").toString() == "tool_result")
                    answered.insert(b.value("tool_use_id").toString());
            }
            continue;
        }
        if (type != "assistant")
            continue;
        const QJsonArray blocks = content.toArray();
        for (qsizetype i = blocks.size() - 1; i >= 0; --i) {
            const QJsonObject block = blocks.at(i).toObject();
            if (block.value("type").toString() != "tool_use" || answered.contains(block.value("id").toString()))
                continue;
            tail.doing = describeStep(block.value("name").toString(), block.value("input").toObject());
            break;
        }
        break;
    }

    // Every step since your last prompt, for "What changed".
    QHash<QString, qsizetype> stepAt;
    QStringList pictures;
    QString cwd;
    for (const QJsonObject &o : entries) {
        if (o.contains("cwd"))
            cwd = o.value("cwd").toString();
        if (o.value("isSidechain").toBool() || o.value("isMeta").toBool())
            continue;
        const QString type = o.value("type").toString();
        const QJsonValue content = o.value("message").toObject().value("content");
        if (type == "user") {
            bool prompt = content.isString();
            for (const QJsonValue &v : content.toArray()) {
                const QJsonObject b = v.toObject();
                const QString bt = b.value("type").toString();
                if (bt == "text")
                    prompt = true;
                if (bt != "tool_result" || !stepAt.contains(b.value("tool_use_id").toString()))
                    continue;
                Step &s = tail.turn[stepAt.value(b.value("tool_use_id").toString())];
                s.done = true;
                s.isError = b.value("is_error").toBool();
                s.result = textsOf(b.value("content")).join('\n').left(4000);
                // Pictures Claude looked at or made: the board shows them.
                if (!s.isError && s.tool == "Read" && Images::usable(s.path))
                    pictures << s.path;
                else if (!s.isError && s.tool == "Bash")
                    pictures << Images::pathsIn(s.result, cwd);
            }
            const QString text = textsOf(content).join(' ').trimmed();
            if (prompt && !text.startsWith('<') && !text.contains("[Request interrupted")) {
                tail.turn.clear();
                tail.lastPath.clear();
                stepAt.clear();
                pictures.clear();
            }
        } else if (type == "assistant") {
            for (const QJsonValue &v : content.toArray()) {
                const QJsonObject b = v.toObject();
                if (b.value("type").toString() == "text")
                    pictures << Images::pathsIn(b.value("text").toString(), cwd);
                if (b.value("type").toString() != "tool_use")
                    continue;
                // Where it is in the project: the newest file it touched.
                const QJsonObject in = b.value("input").toObject();
                QString path = in.value("file_path").toString();
                if (path.isEmpty())
                    path = in.value("notebook_path").toString();
                if (!path.isEmpty())
                    tail.lastPath = QDir::isAbsolutePath(path) || cwd.isEmpty() ? path : QDir(cwd).filePath(path);
                stepAt.insert(b.value("id").toString(), tail.turn.size());
                tail.turn << stepFrom(b.value("name").toString(), b.value("input").toObject());
            }
        }
    }
    // The newest three, each once, oldest first.
    pictures.removeDuplicates();
    tail.images = pictures.mid(std::max<qsizetype>(0, pictures.size() - 3));
    return tail;
}

Tail readTail(const QString &path, qint64 bytes) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return {};
    const qint64 size = file.size();
    if (size > bytes) {
        file.seek(size - bytes);
        file.readLine();  // drop the cut first line
    }
    return parse(file.readAll());
}

QString guess(const Tail &tail, qint64 age) {
    if (tail.last == "end_turn")
        return "done";
    if (tail.last == "tool_use" && age > kWait) {
        // Nothing can be asking for permission in these modes.
        const bool cannotAsk = tail.mode == "bypassPermissions"
                               || (tail.mode == "acceptEdits" && [&] {
                                      for (const QString &t : tail.pendingTools)
                                          if (!edits().contains(t))
                                              return false;
                                      return true;
                                  }());
        if (cannotAsk)
            return age < kBusy * 10 ? "working" : "idle";
        return age < kRecent ? "waiting" : "idle";
    }
    if (tail.last == "tool_use" || tail.last == "assistant" || tail.last == "user")
        return age < kBusy ? "working" : "idle";
    return "idle";
}

qint64 parentPid(qint64 pid) {
    QFile stat(QString("/proc/%1/stat").arg(pid));
    if (pid <= 0 || !stat.open(QIODevice::ReadOnly))
        return 0;
    const QByteArray s = stat.readAll();
    const QList<QByteArray> fields = s.mid(s.lastIndexOf(')') + 2).split(' ');
    return fields.size() > 1 ? fields.at(1).toLongLong() : 0;
}

bool runsUnder(qint64 pid, qint64 ancestor, const std::function<qint64(qint64)> &parentOf) {
    if (ancestor <= 0)
        return false;
    for (int depth = 0; pid > 0 && depth < 32; ++depth) {
        if (pid == ancestor)
            return true;
        if (pid == 1)
            return false;
        pid = parentOf(pid);
    }
    return false;
}

namespace {
int busyness(const QString &status) {
    return status == "waiting" ? 2 : status == "busy" ? 1 : 0;
}
}

QHash<QString, Live> liveSessions(const QString &dir, bool *ok, const std::function<bool(qint64)> &isOurs) {
    QHash<QString, Live> live;
    const QDir d(dir);
    *ok = d.exists();
    if (!*ok)
        return live;
    static const QRegularExpression name("^\\d{1,10}\\.json$");
    for (const QFileInfo &fi : d.entryInfoList({"*.json"}, QDir::Files)) {
        if (!name.match(fi.fileName()).hasMatch())
            continue;
        QFile f(fi.absoluteFilePath());
        if (!f.open(QIODevice::ReadOnly))
            continue;
        const QJsonObject rec = QJsonDocument::fromJson(f.readAll()).object();
        const QString sid = rec.value("sessionId").toString();
        const qint64 pid = rec.value("pid").toInteger();
        if (sid.isEmpty() || pid <= 0)
            continue;
        // A reused pid isn't the process the record names.
        QFile stat(QString("/proc/%1/stat").arg(pid));
        if (!stat.open(QIODevice::ReadOnly))
            continue;
        const QByteArray s = stat.readAll();
        const int close = s.lastIndexOf(')');
        const QList<QByteArray> fields = s.mid(close + 2).split(' ');
        if (fields.size() <= 19 || QString::fromLatin1(fields.at(19)) != rec.value("procStart").toString())
            continue;
        Live found{rec.value("status").toString(), oneLine(rec.value("waitingFor").toString(), 60), pid,
                   isOurs && isOurs(pid)};
        const auto have = live.constFind(sid);
        if (have != live.cend()) {
            // Two copies of one chat. The terminal's is the one to point
            // at; the state is the busier of the two.
            const Live &other = have.value();
            const Live &keep = found.ours && !other.ours ? other : (!found.ours && other.ours ? found : other);
            Live merged = keep;
            const Live &busier = busyness(found.status) > busyness(other.status) ? found : other;
            merged.status = busier.status;
            merged.waitingFor = busier.waitingFor;
            found = merged;
        }
        live.insert(sid, found);
    }
    return live;
}

QString settle(const QString &g, const Live *live, bool known) {
    if (!known)
        return g;
    if (live) {
        if (live->status == "waiting")
            return "waiting";
        if (live->status == "busy")
            return "working";
    }
    // The process is at its prompt, or there is none: nothing is running,
    // whatever the log looks like.
    if (g == "working" || g == "waiting")
        return "idle";
    return g;
}

} // namespace Activity
