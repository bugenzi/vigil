#include "transcript.h"

#include <QJsonObject>

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QRegularExpression>

#include <algorithm>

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

} // namespace

Transcript::Transcript(QObject *parent) : QAbstractListModel(parent) {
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
            {ReasonRole, "reason"}};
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
        int edits = 0, failed = 0, lastRow = 0;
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
                           {"active", f.active}};
    }
    return out;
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
                           {"oldText", r.oldText},
                           {"newText", r.newText},
                           {"done", r.done},
                           {"isError", r.isError},
                           {"result", r.result}};
    }
    return out;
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
    m_lastReason.clear();
    m_cwd.clear();
    m_title.clear();
    m_partial.clear();
    m_offset = 0;
    m_file = file;
    m_sessionId = file.isEmpty() ? QString() : QFileInfo(file).completeBaseName();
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
    if (obj.value("isSidechain").toBool() || obj.value("isMeta").toBool())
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
        } else if (text.startsWith("<local-command") || text.startsWith("<command-") ||
                   text.startsWith("<bash-") || text.startsWith("<user-prompt-submit-hook>")) {
            return; // bookkeeping echoed into the log, not something the user typed
        } else {
            row.kind = "user";
            row.text = text;
        }
        addRow(row);
        if (row.kind == "user")
            m_lastReason.clear(); // a new prompt starts a new turn
    };

    if (type == "user") {
        if (content.isString()) {
            userText(content.toString());
            return;
        }
        for (const QJsonValue &v : content.toArray()) {
            const QJsonObject b = v.toObject();
            const QString bt = b.value("type").toString();
            if (bt == "tool_result") {
                const int row = m_toolRows.value(b.value("tool_use_id").toString(), -1);
                if (row < 0)
                    continue;
                Row &r = m_rows[row];
                r.result = resultText(b.value("content")).left(3000);
                r.isError = b.value("is_error").toBool();
                r.done = true;
                if (!bulk) {
                    emit dataChanged(index(row), index(row));
                    if (isFileEditTool(r.tool))
                        emit workChanged();
                }
            } else if (bt == "text") {
                userText(b.value("text").toString());
            }
        }
        return;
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
            } else if (row.tool == "WebFetch") {
                row.summary = in.value("url").toString();
            } else if (row.tool == "WebSearch") {
                row.summary = in.value("query").toString();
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
            if (isFileEditTool(row.tool))
                addTouched(row.filePath);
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
        if (!bulk && isFileEditTool(row.tool))
            emit workChanged();
    }
}
