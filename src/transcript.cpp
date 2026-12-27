#include "transcript.h"

#include <QJsonObject>

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QRegularExpression>

#include <algorithm>

#include "activity.h"
#include "images.h"

namespace {

QString oneLine(QString s, int max) {
    s = s.trimmed();
    const int nl = s.indexOf('\n');
    if (nl >= 0)
        s = s.left(nl);
    return s.size() > max ? s.left(max) : s;
}

QString compactJson(const QJsonObject &input) {
    const QString s = QString::fromUtf8(QJsonDocument(input).toJson(QJsonDocument::Compact));
    return s.size() > 120 ? s.left(119) + QStringLiteral("…") : s;
}

// Tool results are either a plain string or a list of text blocks.
QString resultText(const QJsonValue &content) {
    if (content.isString())
        return content.toString();
    QStringList parts;
    for (const QJsonValue &v : content.toArray()) {
        const QJsonObject b = v.toObject();
        if (b.value("type").toString() == "text")
            parts << b.value("text").toString();
    }
    return parts.join('\n');
}

bool isFileEditTool(const QString &name) {
    return name == "Edit" || name == "Write" || name == "MultiEdit" || name == "NotebookEdit";
}

// Claude's reasons are shown as short notes in the UI, so a long paragraph is
// cut to keep the work log light.
QString reasonFrom(const QString &text) {
    return text.trimmed().left(600);
}

// Where a file lives, for display: relative to the chat's folder when inside
// it, otherwise absolute with the home folder shortened to "~".
QString displayDir(const QString &path, const QString &cwd) {
    const QString dir = QFileInfo(path).absolutePath();
    if (!cwd.isEmpty()) {
        if (dir == cwd)
            return QString();
        if (dir.startsWith(cwd + '/'))
            return dir.mid(cwd.size() + 1);
    }
    const QString home = QDir::homePath();
    if (dir == home)
        return QStringLiteral("~");
    if (dir.startsWith(home + '/'))
        return QStringLiteral("~") + dir.mid(home.size());
    return dir;
}

// The graph is recomputed from the rows on demand (see fileSummary). It is a
// template because the Row type is private to Transcript.
template <class Rows>
QPair<QVariantList, QVariantList> buildGraph(const Rows &rows, const QList<int> &rowTurn, const QString &cwd) {
    // Maps are collected first so counts can be filled in as calls pile up.
    QList<QVariantMap> nodes;
    QHash<QString, int> nodeAt;
    struct Link {
        QString from, to, action;
        int count = 0;
    };
    QList<Link> links;
    QHash<QString, int> linkAt;

    const auto bump = [](QVariantMap &m, const char *key, int by = 1) { m[key] = m.value(key).toInt() + by; };

    for (int i = 0; i < rows.size(); ++i) {
        const auto &r = rows.at(i);
        const int turn = i < rowTurn.size() ? rowTurn.at(i) : 0;
        if (r.kind == "user") {
            const QString id = QStringLiteral("turn:%1").arg(turn);
            nodeAt.insert(id, int(nodes.size()));
            nodes.append(QVariantMap{{"id", id},
                                     {"kind", "turn"},
                                     {"label", oneLine(r.text, 60)},
                                     {"turn", turn},
                                     {"path", QString()},
                                     {"dir", QString()},
                                     {"group", QString()},
                                     {"reads", 0},
                                     {"edits", 0},
                                     {"created", false},
                                     {"weight", 0},
                                     {"row", i},
                                     {"active", false},
                                     {"timeMs", r.time.toMSecsSinceEpoch()}});
            continue;
        }
        const bool isRead = r.tool == "Read";
        if (r.kind != "tool" || r.filePath.isEmpty() || !(isRead || isFileEditTool(r.tool)))
            continue;

        const QString fileId = QStringLiteral("file:") + r.filePath;
        int at = nodeAt.value(fileId, -1);
        bool firstChange = false;
        if (at < 0) {
            at = int(nodes.size());
            nodeAt.insert(fileId, at);
            const QString dir = displayDir(r.filePath, cwd);
            QString group;
            for (const QString &part : dir.split('/', Qt::SkipEmptyParts)) {
                group = part;
                break;
            }
            nodes.append(QVariantMap{{"id", fileId},
                                     {"kind", "file"},
                                     {"label", QFileInfo(r.filePath).fileName()},
                                     {"turn", 0},
                                     {"path", r.filePath},
                                     {"dir", dir},
                                     {"group", group},
                                     {"reads", 0},
                                     {"edits", 0},
                                     {"created", false},
                                     {"weight", 0},
                                     {"row", i},
                                     {"active", false},
                                     {"timeMs", 0}});
        }
        QVariantMap &f = nodes[at];
        if (isRead) {
            bump(f, "reads");
        } else {
            firstChange = f.value("edits").toInt() == 0;
            bump(f, "edits");
            if (firstChange && r.tool == "Write")
                f["created"] = true;
        }
        f["row"] = i;
        f["timeMs"] = r.time.toMSecsSinceEpoch();
        if (!r.done)
            f["active"] = true;

        if (turn <= 0)
            continue; // before the first prompt there is no turn to link from
        const QString action = isRead ? "read" : (firstChange && r.tool == "Write") ? "create" : "edit";
        const QString from = QStringLiteral("turn:%1").arg(turn);
        const QString key = from + '|' + fileId + '|' + action;
        int l = linkAt.value(key, -1);
        if (l < 0) {
            l = int(links.size());
            linkAt.insert(key, l);
            links.append(Link{from, fileId, action, 0});
        }
        ++links[l].count;
    }

    QVariantList linkOut;
    for (const Link &l : links) {
        linkOut << QVariantMap{{"from", l.from}, {"to", l.to}, {"action", l.action}, {"count", l.count}};
        for (const QString &id : {l.from, l.to}) {
            const int at = nodeAt.value(id, -1);
            if (at >= 0)
                bump(nodes[at], "weight");
        }
    }
    QVariantList nodeOut;
    for (const QVariantMap &n : nodes)
        nodeOut << n;
    return {nodeOut, linkOut};
}

} // namespace

Transcript::Transcript(QObject *parent) : QAbstractListModel(parent), m_imageCache(Images::defaultCacheDir()) {
    // Watching makes appends show up at once; the poll covers editors and
    // filesystems where the watch is dropped (e.g. the file is replaced).
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, &Transcript::readMore);
    m_poll.setInterval(500);
    connect(&m_poll, &QTimer::timeout, this, &Transcript::readMore);
}

int Transcript::rowCount(const QModelIndex &parent) const {
    return parent.isValid() ? 0 : int(m_rows.size());
}

QHash<int, QByteArray> Transcript::roleNames() const {
    return {{KindRole, "kind"},       {TextRole, "text"},       {TimeRole, "time"},
            {ToolRole, "tool"},       {SummaryRole, "summary"}, {FilePathRole, "filePath"},
            {OldTextRole, "oldText"}, {NewTextRole, "newText"}, {ResultRole, "result"},
            {IsErrorRole, "isError"}, {DoneRole, "done"},       {UuidRole, "uuid"},
            {ReasonRole, "reason"},   {ImagesRole, "images"}};
}

QVariant Transcript::data(const QModelIndex &index, int role) const {
    if (!index.isValid() || index.row() < 0 || index.row() >= m_rows.size())
        return {};
    const Row &r = m_rows.at(index.row());
    switch (role) {
    case KindRole: return r.kind;
    case TextRole: return r.text;
    case TimeRole: return r.time;
    case ToolRole: return r.tool;
    case SummaryRole: return r.summary;
    case FilePathRole: return r.filePath;
    case OldTextRole: return r.oldText;
    case NewTextRole: return r.newText;
    case ResultRole: return r.result;
    case IsErrorRole: return r.isError;
    case DoneRole: return r.done;
    case UuidRole: return r.uuid;
    case ReasonRole: return r.reason;
    case ImagesRole: return r.images;
    }
    return {};
}

QVariantMap Transcript::get(int row) const {
    QVariantMap map;
    if (row < 0 || row >= m_rows.size())
        return map;
    const auto names = roleNames();
    for (auto it = names.cbegin(); it != names.cend(); ++it)
        map.insert(QString::fromUtf8(it.value()), data(index(row), it.key()));
    return map;
}

QString Transcript::activeFile() const {
    for (int i = int(m_rows.size()) - 1; i >= 0; --i) {
        const Row &r = m_rows.at(i);
        if (isFileEditTool(r.tool) && !r.filePath.isEmpty() && !r.done)
            return r.filePath;
    }
    return QString();
}

QVariantList Transcript::fileSummary() const {
    // Rows number a few hundred at most, so this is recomputed on demand
    // instead of being cached and kept in sync.
    struct Info {
        QString path;
        int edits = 0, failed = 0, lastRow = 0, added = 0, removed = 0;
        bool created = false, active = false;
    };
    QList<Info> files;
    QHash<QString, int> byPath;
    for (int i = 0; i < m_rows.size(); ++i) {
        const Row &r = m_rows.at(i);
        if (!isFileEditTool(r.tool) || r.filePath.isEmpty())
            continue;
        int at = byPath.value(r.filePath, -1);
        if (at < 0) {
            at = int(files.size());
            byPath.insert(r.filePath, at);
            Info info;
            info.path = r.filePath;
            info.created = r.tool == "Write";
            files.append(info);
        }
        Info &f = files[at];
        ++f.edits;
        if (r.isError)
            ++f.failed;
        else {
            f.added += r.added;
            f.removed += r.removed;
        }
        f.lastRow = i;
        f.active = !r.done; // only the newest call decides
    }
    std::sort(files.begin(), files.end(), [](const Info &a, const Info &b) { return a.lastRow > b.lastRow; });

    QVariantList out;
    for (const Info &f : files) {
        const Row &last = m_rows.at(f.lastRow);
        out << QVariantMap{{"path", f.path},
                           {"name", QFileInfo(f.path).fileName()},
                           {"dir", displayDir(f.path, m_cwd)},
                           {"edits", f.edits},
                           {"created", f.created},
                           {"failed", f.failed},
                           {"lastMs", last.time.toMSecsSinceEpoch()},
                           {"lastReason", last.reason},
                           {"active", f.active},
                           {"added", f.added},
                           {"removed", f.removed}};
    }
    return out;
}

QVariantList Transcript::graphNodes() const {
    return buildGraph(m_rows, m_rowTurn, m_cwd).first;
}

QVariantList Transcript::graphLinks() const {
    return buildGraph(m_rows, m_rowTurn, m_cwd).second;
}

QVariantMap Transcript::usage() const {
    // Defaults are filled here so every documented key is always present.
    QVariantMap u = m_usage;
    const QString model = u.value("model").toString();
    u["model"] = model;
    u["contextTokens"] = u.value("contextTokens").toInt();
    u["outputTokens"] = u.value("outputTokens").toInt();
    u["inputTokens"] = u.value("inputTokens").toInt();
    u["contextLimit"] = model.contains("[1m]") ? 1000000 : 200000;
    u["turns"] = int(m_turnRows.size());
    return u;
}

QVariantList Transcript::replaySteps() const {
    QVariantList out;
    for (int i = 0; i < m_rows.size(); ++i) {
        const Row &r = m_rows.at(i);
        QString kind, words;
        if (r.kind == "user") {
            kind = "prompt";
            words = Activity::oneLine(r.text, 160);
        } else if (r.kind == "tool") {
            QJsonObject in;
            if (!r.filePath.isEmpty())
                in["file_path"] = r.filePath;
            else if (r.tool == "Bash")
                in["command"] = r.command.isEmpty() ? r.summary : r.command;
            else
                in["description"] = r.summary;
            words = Activity::describeStep(r.tool, in);
            kind = isFileEditTool(r.tool) ? "edit" : r.tool == "Read" ? "read" : r.tool == "Bash" ? "run" : "other";
            if (r.tool == "TodoWrite")
                continue;
        } else {
            continue;
        }
        out << QVariantMap{{"row", i},           {"kind", kind},          {"words", words},
                           {"path", r.filePath}, {"images", r.images},    {"timeMs", r.time.toMSecsSinceEpoch()},
                           {"added", r.added},   {"removed", r.removed},  {"isError", r.isError},
                           {"done", r.done}};
    }
    return out;
}

QStringList Transcript::allImages() const {
    QStringList out;
    for (const Row &r : m_rows)
        for (const QString &p : r.images)
            if (!out.contains(p))
                out << p;
    return out;
}

QVariantMap Transcript::turnChanges(int row, bool newestDone) const {
    if (row < 0 || row >= m_rows.size() || m_rows.at(row).kind != "assistant")
        return {};
    const int turn = m_rowTurn.value(row);
    if (!newestDone && turn == m_turnRows.size())
        return {};
    // Only Claude's last words in the turn carry the note.
    for (int i = row + 1; i < m_rows.size() && m_rowTurn.at(i) == turn; ++i)
        if (m_rows.at(i).kind == "assistant" || m_rows.at(i).kind == "tool")
            return {};
    QList<Activity::Step> steps;
    for (int i = row; i >= 0 && m_rowTurn.at(i) == turn; --i) {
        const Row &r = m_rows.at(i);
        if (r.kind != "tool")
            continue;
        Activity::Step s;
        s.tool = r.tool;
        s.path = r.filePath;
        s.command = r.command;
        s.added = r.added;
        s.removed = r.removed;
        s.done = r.done;
        s.isError = r.isError;
        s.result = r.result;
        steps.prepend(s);
    }
    if (steps.isEmpty())
        return {};
    return Activity::summarize(steps);
}

QVariantList Transcript::fileEdits(const QString &path) const {
    QVariantList out;
    for (int i = 0; i < m_rows.size(); ++i) {
        const Row &r = m_rows.at(i);
        if (!isFileEditTool(r.tool) || r.filePath != path)
            continue;
        out << QVariantMap{{"row", i},
                           {"timeMs", r.time.toMSecsSinceEpoch()},
                           {"tool", r.tool},
                           {"reason", r.reason},
                           {"images", r.images},
                           {"oldText", r.oldText},
                           {"newText", r.newText},
                           {"done", r.done},
                           {"isError", r.isError},
                           {"result", r.result}};
    }
    return out;
}

QString Transcript::parentFile() const {
    if (!m_isAgent)
        return {};
    // <project>/<session id>/subagents/agent-x.jsonl -> <project>/<session id>.jsonl
    QDir sessionDir = QFileInfo(m_file).dir();  // subagents
    sessionDir.cdUp();                           // <session id>
    return QFileInfo(sessionDir.absolutePath()).absolutePath() + "/" + sessionDir.dirName() + ".jsonl";
}

void Transcript::load(const QString &file) {
    const QString oldCwd = m_cwd, oldTitle = m_title;
    const QStringList oldTouched = m_touched;
    const int oldCount = int(m_rows.size());

    if (!m_watcher.files().isEmpty())
        m_watcher.removePaths(m_watcher.files());
    m_poll.stop();

    beginResetModel();
    m_rows.clear();
    m_toolRows.clear();
    m_touched.clear();
    m_todos.clear();
    m_skillOrder.clear();
    m_skills.clear();
    m_lastReason.clear();
    m_rowTurn.clear();
    m_turnRows.clear();
    m_usage.clear();
    m_usageSeen.clear();
    m_cwd.clear();
    m_title.clear();
    m_partial.clear();
    m_offset = 0;
    m_file = file;
    m_sessionId = file.isEmpty() ? QString() : QFileInfo(file).completeBaseName();
    // A helper agent's own log lives in <session>/subagents/ and every line
    // in it is marked as a side chat, so those lines must be shown here.
    m_isAgent = file.contains(QStringLiteral("/subagents/"));
    if (!file.isEmpty()) {
        // While bulk-loading, rows are added silently; the reset tells views.
        m_bulk = true;
        readMore();
        m_bulk = false;
    }
    endResetModel();

    if (!file.isEmpty()) {
        m_watcher.addPath(file);
        m_poll.start();
    }
    emit loaded();
    emit workChanged();
    emit usageChanged();
    if (m_cwd != oldCwd) emit cwdChanged();
    if (m_title != oldTitle) emit titleChanged();
    if (m_touched != oldTouched) emit touchedFilesChanged();
    if (oldCount != m_rows.size()) emit countChanged();
}

void Transcript::readMore() {
    if (m_file.isEmpty())
        return;
    QFile f(m_file);
    if (!f.open(QIODevice::ReadOnly))
        return;
    if (f.size() < m_offset) {
        f.close();
        load(m_file); // truncated or replaced: start over
        return;
    }
    // The watcher forgets a file that was replaced rather than appended to.
    if (!m_watcher.files().contains(m_file))
        m_watcher.addPath(m_file);
    if (f.size() == m_offset)
        return;
    f.seek(m_offset);
    const QByteArray data = f.readAll();
    m_offset += data.size();
    m_partial += data;

    // Only complete lines are parsed; a half-written last line waits for the
    // rest of its bytes.
    int start = 0;
    for (int nl; (nl = m_partial.indexOf('\n', start)) >= 0; start = nl + 1)
        consumeLine(m_partial.mid(start, nl - start));
    m_partial.remove(0, start);
}

void Transcript::consumeLine(const QByteArray &line) {
    if (line.trimmed().isEmpty())
        return;
    const QJsonObject obj = QJsonDocument::fromJson(line).object();
    if (obj.isEmpty())
        return;
    const bool bulk = m_bulk;

    const auto addRow = [&](const Row &row) {
        // A real prompt opens a turn; every row belongs to the turn it follows.
        if (row.kind == "user")
            m_turnRows.append(int(m_rows.size()));
        m_rowTurn.append(int(m_turnRows.size()));
        if (bulk) {
            m_rows.append(row);
            return;
        }
        beginInsertRows({}, int(m_rows.size()), int(m_rows.size()));
        m_rows.append(row);
        endInsertRows();
        emit countChanged();
    };
    const auto addTouched = [&](const QString &path) {
        if (path.isEmpty() || m_touched.contains(path))
            return;
        m_touched << path;
        if (!bulk)
            emit touchedFilesChanged();
    };

    const QString type = obj.value("type").toString();
    if (type == "ai-title") {
        const QString t = obj.value("aiTitle").toString();
        if (!t.isEmpty() && t != m_title) {
            m_title = t;
            if (!bulk)
                emit titleChanged();
        }
        return;
    }
    if (type != "user" && type != "assistant")
        return;
    if ((obj.value("isSidechain").toBool() && !m_isAgent) || obj.value("isMeta").toBool())
        return;

    const QString cwd = obj.value("cwd").toString();
    if (!cwd.isEmpty() && cwd != m_cwd) {
        m_cwd = cwd;
        if (!bulk)
            emit cwdChanged();
    }
    const QDateTime time = QDateTime::fromString(obj.value("timestamp").toString(), Qt::ISODateWithMs);
    const QString uuid = obj.value("uuid").toString();
    const QJsonValue content = obj.value("message").toObject().value("content");

    const auto userText = [&](const QString &raw) {
        QString text = raw;
        static const QRegularExpression reminder("<system-reminder>.*?</system-reminder>",
                                                 QRegularExpression::DotMatchesEverythingOption);
        text.remove(reminder);
        text = text.trimmed();
        if (text.isEmpty())
            return;
        Row row;
        row.time = time;
        row.uuid = uuid;
        if (text.contains("<command-name>")) {
            static const QRegularExpression name("<command-name>(.*?)</command-name>",
                                                 QRegularExpression::DotMatchesEverythingOption);
            const auto m = name.match(text);
            if (!m.hasMatch())
                return;
            row.kind = "notice";
            row.text = m.captured(1).trimmed();
            noteSkill(row.text, true);
        } else if (text.startsWith("<local-command") || text.startsWith("<command-") ||
                   text.startsWith("<bash-") || text.startsWith("<user-prompt-submit-hook>")) {
            return; // bookkeeping echoed into the log, not something the user typed
        } else {
            row.kind = "user";
            row.text = text;
            row.images = Images::pathsIn(text, m_cwd);
        }
        addRow(row);
        if (row.kind == "user") {
            m_lastReason.clear(); // a new prompt starts a new turn
            if (!bulk) {
                emit workChanged();
                emit usageChanged(); // the turn count changed
            }
        } else if (row.kind == "notice" && !bulk) {
            emit workChanged(); // a /command may be a skill
        }
    };

    if (type == "user") {
        if (content.isString()) {
            userText(content.toString());
            return;
        }
        QStringList pasted;
        for (const QJsonValue &v : content.toArray()) {
            const QJsonObject b = v.toObject();
            const QString bt = b.value("type").toString();
            if (bt == "tool_result") {
                const int row = m_toolRows.value(b.value("tool_use_id").toString(), -1);
                if (row < 0)
                    continue;
                Row &r = m_rows[row];
                const QString full = resultText(b.value("content"));
                r.result = full.left(3000);
                r.isError = b.value("is_error").toBool();
                r.done = true;
                r.images.clear();
                if (!r.isError) {
                    if (r.tool == "Read" && Images::usable(r.filePath))
                        r.images << r.filePath;
                    for (const QJsonValue &c : b.value("content").toArray())
                        if (r.images.isEmpty() && c.toObject().value("type").toString() == "image") {
                            const QString saved = Images::fromBlock(c.toObject(), m_imageCache);
                            if (!saved.isEmpty())
                                r.images << saved;
                        }
                    // Commands and other tools may say where they saved one.
                    static const QSet<QString> quiet{"Read", "Grep", "Glob", "Edit", "MultiEdit", "Write",
                                                     "NotebookEdit", "TodoWrite", "Task", "Agent"};
                    if (r.images.isEmpty() && !quiet.contains(r.tool))
                        r.images = Images::pathsIn(full.left(20000), m_cwd);
                }
                if (!bulk) {
                    emit dataChanged(index(row), index(row));
                    if (isFileEditTool(r.tool) || r.tool == "Read")
                        emit workChanged();
                }
            } else if (bt == "text") {
                userText(b.value("text").toString());
            } else if (bt == "image") {
                const QString saved = Images::fromBlock(b, m_imageCache);
                if (!saved.isEmpty() && pasted.size() < Images::kMaxPerRow)
                    pasted << saved;
            }
        }
        // Pictures pasted with a prompt join that prompt's row.
        if (!pasted.isEmpty()) {
            if (m_rows.isEmpty() || m_rows.last().kind != "user" || m_rows.last().uuid != uuid) {
                Row row;
                row.time = time;
                row.uuid = uuid;
                row.kind = "user";
                row.text = tr("(a picture)");
                addRow(row);
            }
            m_rows.last().images << pasted;
            if (!bulk)
                emit dataChanged(index(int(m_rows.size()) - 1), index(int(m_rows.size()) - 1));
        }
        return;
    }

    // Assistant lines carry usage; a message split over several lines repeats
    // it with the same id, so each id is counted once.
    {
        const QJsonObject msg = obj.value("message").toObject();
        const QJsonObject use = msg.value("usage").toObject();
        const QString id = msg.value("id").toString();
        if (!use.isEmpty() && (id.isEmpty() || !m_usageSeen.contains(id))) {
            if (!id.isEmpty())
                m_usageSeen.insert(id);
            const int in = use.value("input_tokens").toInt() + use.value("cache_read_input_tokens").toInt() +
                           use.value("cache_creation_input_tokens").toInt();
            const int out = use.value("output_tokens").toInt();
            m_usage["contextTokens"] = in;
            m_usage["inputTokens"] = m_usage.value("inputTokens").toInt() + in;
            m_usage["outputTokens"] = m_usage.value("outputTokens").toInt() + out;
            const QString model = msg.value("model").toString();
            if (!model.isEmpty())
                m_usage["model"] = model;
            if (!bulk)
                emit usageChanged();
        }
    }

    // Assistant: one row per block, since a message may span several lines.
    if (content.isString()) {
        if (!content.toString().trimmed().isEmpty()) {
            Row row;
            row.kind = "assistant";
            row.text = content.toString();
            m_lastReason = reasonFrom(row.text);
            row.time = time;
            row.uuid = uuid;
            addRow(row);
        }
        return;
    }
    for (const QJsonValue &v : content.toArray()) {
        const QJsonObject b = v.toObject();
        const QString bt = b.value("type").toString();
        Row row;
        row.time = time;
        row.uuid = uuid;
        if (bt == "text" || bt == "thinking") {
            row.text = b.value(bt).toString();
            if (row.text.trimmed().isEmpty())
                continue;
            row.kind = bt == "text" ? "assistant" : "thinking";
            if (bt == "text")
                row.images = Images::pathsIn(row.text, m_cwd);
            if (bt == "text")
                m_lastReason = reasonFrom(row.text);
        } else if (bt == "tool_use") {
            const QJsonObject in = b.value("input").toObject();
            row.kind = "tool";
            row.tool = b.value("name").toString();
            row.toolUseId = b.value("id").toString();
            row.reason = m_lastReason;
            const QString path = in.value("file_path").toString();
            const QString nbPath = in.value("notebook_path").toString();
            if (row.tool == "Bash") {
                row.summary = oneLine(in.value("command").toString(), 200);
                if (row.summary.isEmpty())
                    row.summary = oneLine(in.value("description").toString(), 200);
            } else if (row.tool == "Read" || isFileEditTool(row.tool)) {
                row.filePath = path.isEmpty() ? nbPath : path;
                row.summary = row.filePath;
            } else if (row.tool == "Grep" || row.tool == "Glob") {
                row.summary = in.value("pattern").toString();
            } else if (row.tool == "Task" || row.tool == "Agent") {
                row.summary = in.value("description").toString();
            } else if (row.tool == "Skill") {
                row.summary = in.value("skill").toString().trimmed();
                noteSkill(row.summary, false);
                const QString args = oneLine(in.value("args").toString(), 160);
                if (!args.isEmpty())
                    row.summary += " " + args;
            } else if (row.tool == "WebFetch") {
                row.summary = in.value("url").toString();
            } else if (row.tool == "WebSearch") {
                row.summary = in.value("query").toString();
            } else if (row.tool == "SendMessage") {
                // "to a3f9c2e…: the message", so the id can show as a chip.
                row.summary = tr("to %1: %2").arg(in.value("to").toString(),
                                                  oneLine(in.value("message").toString(), 160));
            } else if (row.tool.startsWith("Task") && (in.contains("task_id") || in.contains("taskId"))) {
                const QString id = in.value(in.contains("task_id") ? "task_id" : "taskId").toString();
                const QString more = oneLine(in.value("description").toString().isEmpty()
                                                 ? in.value("subject").toString() : in.value("description").toString(), 160);
                row.summary = more.isEmpty() ? id : id + " · " + more;
            } else if (row.tool == "TodoWrite") {
                row.summary = tr("Updated the to-do list");
            } else {
                row.summary = compactJson(in);
            }
            if (row.tool == "Edit") {
                row.oldText = in.value("old_string").toString();
                row.newText = in.value("new_string").toString();
            } else if (row.tool == "MultiEdit") {
                QStringList olds, news;
                for (const QJsonValue &e : in.value("edits").toArray()) {
                    olds << e.toObject().value("old_string").toString();
                    news << e.toObject().value("new_string").toString();
                }
                row.oldText = olds.join("\n…\n");
                row.newText = news.join("\n…\n");
            } else if (row.tool == "Write") {
                row.newText = in.value("content").toString().left(4000);
            } else if (row.tool == "NotebookEdit") {
                row.newText = in.value("new_source").toString().left(4000);
            }
            if (isFileEditTool(row.tool)) {
                addTouched(row.filePath);
                const Activity::Step step = Activity::stepFrom(row.tool, in);
                row.added = step.added;
                row.removed = step.removed;
            }
            if (row.tool == "Bash")
                row.command = in.value("command").toString();
            if (row.tool == "TodoWrite") {
                // TaskCreate/TaskUpdate (newer Claude Code) are not mapped: their
                // ids only appear in free-text results, which is too fragile.
                m_todos.clear();
                for (const QJsonValue &t : in.value("todos").toArray()) {
                    const QJsonObject o = t.toObject();
                    m_todos << QVariantMap{{"content", o.value("content").toString()},
                                           {"activeForm", o.value("activeForm").toString()},
                                           {"status", o.value("status").toString()}};
                }
                if (!bulk)
                    emit workChanged();
            }
            if (!row.toolUseId.isEmpty())
                m_toolRows.insert(row.toolUseId, int(m_rows.size()));
        } else {
            continue;
        }
        addRow(row);
        if (!bulk && (isFileEditTool(row.tool) || row.tool == "Read" || row.tool == "Skill"))
            emit workChanged();
    }
}

// Called just before the row is added, so its index is the current count.
void Transcript::noteSkill(const QString &rawName, bool byYou) {
    QString name = rawName.trimmed();
    if (name.startsWith('/'))
        name.remove(0, 1);
    if (name.isEmpty())
        return;
    QVariantMap &s = m_skills[name];
    if (s.isEmpty()) {
        m_skillOrder << name;
        s["name"] = name;
        s["byYou"] = byYou;
    }
    s["count"] = s.value("count").toInt() + 1;
    s["row"] = int(m_rows.size());
}

QVariantList Transcript::skillsUsed() const {
    QVariantList out;
    for (const QString &name : m_skillOrder)
        out << m_skills.value(name);
    return out;
}
