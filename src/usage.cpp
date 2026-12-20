#include "usage.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMutex>
#include <QPointer>
#include <QSet>
#include <QThreadPool>
#include <algorithm>
#include <functional>

namespace {

// One reply's usage.
struct Entry {
    QDate date;
    QString id, model, cwd;
    qint64 input = 0, output = 0, cacheRead = 0, cacheWrite = 0;
};

struct FileEntries {
    qint64 mtime = 0, size = 0;
    QList<Entry> entries;
};

// Logs only grow, so a file whose size and time are unchanged is not read
// again. Shared by every scan; the mutex keeps two scans from racing.
QMutex &cacheLock() {
    static QMutex m;
    return m;
}
QHash<QString, FileEntries> &cache() {
    static QHash<QString, FileEntries> c;
    return c;
}

QList<Entry> readFile(const QString &path) {
    QList<Entry> out;
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return out;
    QSet<QString> seen;
    QString cwd;
    while (!f.atEnd()) {
        const QByteArray line = f.readLine();
        if (cwd.isEmpty() && line.contains("\"cwd\"")) {
            const QJsonObject o = QJsonDocument::fromJson(line).object();
            cwd = o.value("cwd").toString();
        }
        // Cheap tests first: most lines are not replies with usage.
        if (!line.contains("\"usage\"") || !line.contains("\"assistant\""))
            continue;
        const QJsonObject o = QJsonDocument::fromJson(line).object();
        if (o.value("type").toString() != "assistant")
            continue;
        const QJsonObject message = o.value("message").toObject();
        const QJsonObject usage = message.value("usage").toObject();
        if (usage.isEmpty())
            continue;
        // One reply is written once per part, with the same id and usage.
        const QString id = message.value("id").toString();
        if (!id.isEmpty()) {
            if (seen.contains(id))
                continue;
            seen.insert(id);
        }
        const QDateTime at = QDateTime::fromString(o.value("timestamp").toString(), Qt::ISODateWithMs);
        if (!at.isValid())
            continue;
        if (o.value("cwd").isString())
            cwd = o.value("cwd").toString();
        Entry e;
        e.date = at.toLocalTime().date();
        e.id = id;
        e.model = message.value("model").toString();
        e.cwd = cwd;
        e.input = usage.value("input_tokens").toInteger();
        e.output = usage.value("output_tokens").toInteger();
        e.cacheRead = usage.value("cache_read_input_tokens").toInteger();
        e.cacheWrite = usage.value("cache_creation_input_tokens").toInteger();
        // Claude Code's own placeholder replies carry no real model.
        if (e.model == "<synthetic>" && e.input + e.output == 0)
            continue;
        out << e;
    }
    return out;
}

struct Totals {
    qint64 input = 0, output = 0, cacheRead = 0, cacheWrite = 0, replies = 0;
    void add(const Entry &e) {
        input += e.input;
        output += e.output;
        cacheRead += e.cacheRead;
        cacheWrite += e.cacheWrite;
        ++replies;
    }
    qint64 most() const { return input + output; }
    QVariantMap map() const {
        // Doubles, so QML gets plain numbers even past 2^31.
        return {{"input", double(input)},
                {"output", double(output)},
                {"cacheRead", double(cacheRead)},
                {"cacheWrite", double(cacheWrite)},
                {"replies", double(replies)}};
    }
};

// The chat a log belongs to: its own id, or for a helper agent
// (<id>/subagents/agent-x.jsonl) the chat that started it.
QString chatOf(const QString &path) {
    const QFileInfo fi(path);
    if (fi.dir().dirName() == "subagents")
        return QFileInfo(fi.dir().absolutePath()).dir().dirName();
    return fi.completeBaseName();
}

template <typename Key>
QVariantList ranked(const QHash<Key, Totals> &by, const char *keyName, int limit,
                    const std::function<void(const Key &, QVariantMap &)> &extra = {}) {
    QList<Key> keys = by.keys();
    std::sort(keys.begin(), keys.end(), [&](const Key &a, const Key &b) {
        const qint64 ma = by.value(a).most(), mb = by.value(b).most();
        return ma != mb ? ma > mb : a < b;
    });
    QVariantList out;
    for (const Key &k : std::as_const(keys)) {
        if (limit >= 0 && out.size() >= limit)
            break;
        QVariantMap m = by.value(k).map();
        m[keyName] = k;
        if (extra)
            extra(k, m);
        out << m;
    }
    return out;
}

} // namespace

Usage::Usage(const QString &projectsDir, QObject *parent)
    : QObject(parent), m_dir(projectsDir.isEmpty() ? QDir::homePath() + "/.claude/projects" : projectsDir) {}

void Usage::refresh() {
    if (m_busy)
        return;
    m_busy = true;
    emit changed();
    QPointer<Usage> self(this);
    const QString dir = m_dir;
    QThreadPool::globalInstance()->start([self, dir] {
        const QVariantMap report = Usage::scan(dir, QDate::currentDate());
        QMetaObject::invokeMethod(qApp, [self, report] {
            if (!self)
                return;
            self->m_report = report;
            self->m_busy = false;
            emit self->changed();
        }, Qt::QueuedConnection);
    });
}

QVariantMap Usage::scan(const QString &projectsDir, const QDate &today) {
    QMutexLocker lock(&cacheLock());
    const QDate first = today.addDays(-6);

    QStringList paths;
    QDirIterator it(projectsDir, {"*.jsonl"}, QDir::Files, QDirIterator::Subdirectories);
    while (it.hasNext())
        paths << it.next();
    paths.sort();

    Totals todayT, weekT;
    QHash<QDate, Totals> byDay;
    QHash<QString, Totals> byProject, byChat, byModel;
    QHash<QString, QString> cwdOfProject, projectOfChat;
    QSet<QString> seen;
    QSet<QString> kept;
    for (const QString &path : std::as_const(paths)) {
        const QFileInfo fi(path);
        kept.insert(path);
        FileEntries &cached = cache()[path];
        // Old logs can't hold this week's replies; skip reading them.
        const qint64 mtime = fi.lastModified().toMSecsSinceEpoch();
        if (cached.mtime != mtime || cached.size != fi.size()) {
            cached.mtime = mtime;
            cached.size = fi.size();
            cached.entries = fi.lastModified().date() < first.addDays(-1) ? QList<Entry>() : readFile(path);
        }
        const QString chat = chatOf(path);
        for (const Entry &e : std::as_const(cached.entries)) {
            if (e.date < first || e.date > today)
                continue;
            // The same reply can show up in two logs (a resumed chat).
            if (!e.id.isEmpty()) {
                if (seen.contains(e.id))
                    continue;
                seen.insert(e.id);
            }
            const QString project = e.cwd.isEmpty() ? fi.dir().dirName() : QFileInfo(e.cwd).fileName();
            weekT.add(e);
            if (e.date == today)
                todayT.add(e);
            byDay[e.date].add(e);
            byProject[project].add(e);
            if (!e.cwd.isEmpty())
                cwdOfProject.insert(project, e.cwd);
            byChat[chat].add(e);
            projectOfChat.insert(chat, project);
            byModel[e.model.isEmpty() ? QStringLiteral("unknown") : e.model].add(e);
        }
    }
    for (auto c = cache().begin(); c != cache().end();)
        c = kept.contains(c.key()) ? std::next(c) : cache().erase(c);

    QVariantList days;
    for (QDate d = first; d <= today; d = d.addDays(1)) {
        QVariantMap m = byDay.value(d).map();
        m["date"] = d.toString(Qt::ISODate);
        days << m;
    }
    QList<QString> models = byModel.keys();
    std::sort(models.begin(), models.end(), [&](const QString &a, const QString &b) {
        const qint64 oa = byModel.value(a).output, ob = byModel.value(b).output;
        return oa != ob ? oa > ob : a < b;
    });
    QVariantList modelList;
    for (const QString &m : std::as_const(models)) {
        QVariantMap row = byModel.value(m).map();
        row["model"] = m;
        modelList << row;
    }
    return {{"today", todayT.map()},
            {"week", weekT.map()},
            {"days", days},
            {"projects", ranked<QString>(byProject, "project", 12,
                                         [&](const QString &k, QVariantMap &m) { m["cwd"] = cwdOfProject.value(k); })},
            {"chats", ranked<QString>(byChat, "id", 12,
                                      [&](const QString &k, QVariantMap &m) { m["project"] = projectOfChat.value(k); })},
            {"models", modelList},
            {"files", int(paths.size())}};
}
