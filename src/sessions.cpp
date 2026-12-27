#include "sessions.h"

#include <QCoreApplication>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>
#include <algorithm>

#include "activity.h"

namespace {

constexpr int kMaxSessions = 300;
constexpr qint64 kHeadBytes = 64 * 1024;

constexpr qint64 kActivityAge = 7LL * 24 * 3600 * 1000;

struct Info {
    qint64 mtime = 0, size = 0;
    QVariantMap map; // everything except "live", which depends on the clock
    bool hasTail = false;
    Activity::Tail tail;
};

// Chats that other tools cache across refreshes; keyed by absolute path so an
// unchanged file costs one stat() instead of a multi-megabyte scan.
QHash<QString, Info> &cache() {
    static QHash<QString, Info> c;
    return c;
}

QString firstLine(QString text) {
    text = text.trimmed();
    const int nl = text.indexOf('\n');
    if (nl >= 0)
        text = text.left(nl).trimmed();
    return text.size() > 80 ? text.left(79).trimmed() + QStringLiteral("…") : text;
}

// Returns the human-typed prompt text of a user line, or "" when the line is
// bookkeeping (slash-command echoes, hook output, system reminders).
QString promptText(const QJsonObject &obj) {
    if (obj.value("type").toString() != "user" || obj.value("isMeta").toBool() || obj.value("isSidechain").toBool())
        return {};
    const QJsonValue content = obj.value("message").toObject().value("content");
    QString text;
    if (content.isString()) {
        text = content.toString();
    } else {
        for (const QJsonValue &block : content.toArray()) {
            const QJsonObject b = block.toObject();
            if (b.value("type").toString() == "text")
                text += b.value("text").toString() + '\n';
        }
    }
    static const QRegularExpression reminder("<system-reminder>.*?</system-reminder>",
                                             QRegularExpression::DotMatchesEverythingOption);
    text.remove(reminder);
    text = text.trimmed();
    if (text.isEmpty() || text.startsWith('<') || text.startsWith('['))
        return {};
    return text;
}

Info scan(const QFileInfo &fi) {
    Info info;
    info.mtime = fi.lastModified().toMSecsSinceEpoch();
    info.size = fi.size();
    QString cwd, prompt, title;

    QFile file(fi.absoluteFilePath());
    if (file.open(QIODevice::ReadOnly)) {
        // The head holds the cwd and the first prompt; a truncated last line
        // is dropped because it would not parse anyway.
        QByteArray head = file.read(kHeadBytes);
        if (file.size() > kHeadBytes) {
            const int cut = head.lastIndexOf('\n');
            head = cut >= 0 ? head.left(cut) : QByteArray();
        }
        for (const QByteArray &line : head.split('\n')) {
            if (!cwd.isEmpty() && !prompt.isEmpty())
                break;
            if (line.isEmpty())
                continue;
            const bool wantsCwd = cwd.isEmpty() && line.contains("\"cwd\"");
            const bool wantsPrompt = prompt.isEmpty() && line.contains("\"user\"");
            if (!wantsCwd && !wantsPrompt)
                continue;
            const QJsonObject obj = QJsonDocument::fromJson(line).object();
            if (wantsCwd && obj.value("cwd").isString())
                cwd = obj.value("cwd").toString();
            if (wantsPrompt)
                prompt = firstLine(promptText(obj));
        }

        // Titles are rewritten as the chat goes on, so the last one wins. A
        // substring test avoids JSON-parsing every (possibly huge) line.
        file.seek(0);
        QByteArray last;
        while (!file.atEnd()) {
            const QByteArray line = file.readLine();
            if (line.contains("\"ai-title\""))
                last = line;
        }
        if (!last.isEmpty()) {
            const QJsonObject obj = QJsonDocument::fromJson(last).object();
            if (obj.value("type").toString() == "ai-title")
                title = firstLine(obj.value("aiTitle").toString());
        }
    }

    QString project = QFileInfo(cwd).fileName();
    if (cwd.isEmpty() || project.isEmpty())
        project = fi.dir().dirName();
    if (title.isEmpty())
        title = prompt;
    if (title.isEmpty())
        title = Sessions::tr("Untitled chat");

    info.map = {{"id", fi.completeBaseName()},
                {"file", fi.absoluteFilePath()},
                {"cwd", cwd},
                {"project", project},
                {"title", title},
                {"updatedMs", info.mtime}};
    return info;
}

} // namespace

Sessions::Sessions(const QString &projectsDir, QObject *parent, const QString &liveDir, const QString &seenFile)
    : QObject(parent),
      m_dir(projectsDir.isEmpty() ? QDir::homePath() + "/.claude/projects" : projectsDir),
      m_liveDir(liveDir.isEmpty() ? QDir::homePath() + "/.claude/sessions" : liveDir),
      m_seenFile(seenFile.isEmpty()
                     ? QStandardPaths::writableLocation(QStandardPaths::GenericStateLocation) + "/vigil/seen.json"
                     : seenFile) {
    m_self = QCoreApplication::applicationPid();
    loadSeen();
    // File edits inside an already-watched folder do not fire directoryChanged,
    // so the poll is what notices a chat growing; the watcher only speeds up
    // new chats and folders.
    m_debounce.setSingleShot(true);
    m_debounce.setInterval(250);
    connect(&m_debounce, &QTimer::timeout, this, &Sessions::refresh);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, &m_debounce, qOverload<>(&QTimer::start));
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, &m_debounce, qOverload<>(&QTimer::start));
    m_poll.setInterval(3000);
    connect(&m_poll, &QTimer::timeout, this, &Sessions::refresh);
    m_poll.start();
    refresh();
}

void Sessions::refresh() {
    const QDir root(m_dir);
    QString error;
    QList<QFileInfo> files;
    QStringList dirs;
    // No projects folder yet just means no chats yet (Claude Code makes it
    // on the first chat): the list says so calmly, it is not an error.
    if (root.exists()) {
        dirs << m_dir;
        const auto subdirs = root.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot);
        for (const QFileInfo &sub : subdirs) {
            dirs << sub.absoluteFilePath();
            files += QDir(sub.absoluteFilePath()).entryInfoList({"*.jsonl"}, QDir::Files);
        }
    }

    const QStringList watched = m_watcher.directories();
    QStringList missing;
    for (const QString &d : std::as_const(dirs))
        if (!watched.contains(d))
            missing << d;
    if (!missing.isEmpty())
        m_watcher.addPaths(missing);

    std::sort(files.begin(), files.end(), [](const QFileInfo &a, const QFileInfo &b) {
        return a.lastModified() > b.lastModified();
    });
    if (files.size() > kMaxSessions)
        files = files.mid(0, kMaxSessions);

    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    bool known = false;
    const QHash<QString, Activity::Live> running =
        Activity::liveSessions(m_liveDir, &known, [this](qint64 pid) { return isOurs(pid); });
    QVariantList list;
    QHash<QString, Info> kept;
    int needsYou = 0, working = 0;
    for (const QFileInfo &fi : std::as_const(files)) {
        const QString path = fi.absoluteFilePath();
        const qint64 mtime = fi.lastModified().toMSecsSinceEpoch();
        Info info = cache().value(path);
        if (info.map.isEmpty() || info.mtime != mtime || info.size != fi.size())
            info = scan(fi);
        // The end of the log says what the chat is doing; only recent chats
        // are read, and only again when they change.
        if (!info.hasTail && now - mtime < kActivityAge) {
            info.tail = Activity::readTail(path);
            info.hasTail = true;
        }
        kept.insert(path, info);
        QVariantMap map = info.map;
        const QString id = map.value("id").toString();
        map["live"] = now - mtime < 2 * 60 * 1000;
        map["agents"] = agentsOf(fi, now);

        const auto found = running.constFind(id);
        const Activity::Live *live = found != running.cend() ? &found.value() : nullptr;
        const QString state = info.hasTail
                                  ? Activity::settle(Activity::guess(info.tail, (now - mtime) / 1000), live, known)
                                  : QStringLiteral("idle");
        const bool unread = state == "done" && mtime > std::max(m_seen.value(id), m_seenSince);
        map["state"] = state;
        map["said"] = info.tail.said;
        map["asked"] = info.tail.asked;
        map["doing"] = state == "working" || state == "waiting" ? info.tail.doing : QString();
        map["waitingFor"] = state == "waiting" && live ? live->waitingFor : QString();
        map["unread"] = unread;
        map["inTerminal"] = live && !live->ours;
        map["pid"] = live && !live->ours ? live->pid : 0;
        map["recent"] = info.tail.recent;
        map["recentTools"] = info.tail.recentTools;
        map["images"] = info.tail.images;
        map["filePath"] = state == "working" || state == "waiting" ? info.tail.lastPath : QString();
        // What the finished turn changed, for Done and Your turn cards.
        map["changes"] = state == "done" ? Activity::summarize(info.tail.turn) : QVariantMap();
        map["needsYou"] = state == "waiting" || unread;
        needsYou += state == "waiting" || unread;
        working += state == "working";
        list << map;
    }
    // Dropping entries for deleted files keeps the cache bounded.
    for (auto it = cache().begin(); it != cache().end();)
        it = kept.contains(it.key()) ? std::next(it) : cache().erase(it);
    for (auto it = kept.cbegin(); it != kept.cend(); ++it)
        cache().insert(it.key(), it.value());

    if (list != m_sessions || error != m_error) {
        m_sessions = list;
        m_error = error;
        m_needsYou = needsYou;
        m_working = working;
        emit changed();
    }
}

void Sessions::loadSeen() {
    QFile f(m_seenFile);
    if (!f.open(QIODevice::ReadOnly)) {
        // First run: everything that already finished counts as read, so
        // the "Needs you" list starts calm instead of full.
        m_seenSince = QDateTime::currentMSecsSinceEpoch();
        saveSeen();
        return;
    }
    const QJsonObject obj = QJsonDocument::fromJson(f.readAll()).object();
    m_seenSince = obj.value("since").toInteger();
    const QJsonObject chats = obj.value("chats").toObject();
    for (auto it = chats.begin(); it != chats.end(); ++it)
        m_seen.insert(it.key(), it.value().toInteger());
}

void Sessions::saveSeen() const {
    QDir().mkpath(QFileInfo(m_seenFile).path());
    // Only chats still listed are kept, so the file stays small.
    QSet<QString> listed;
    for (const QVariant &v : m_sessions)
        listed.insert(v.toMap().value("id").toString());
    QJsonObject chats;
    for (auto it = m_seen.cbegin(); it != m_seen.cend(); ++it)
        if (listed.isEmpty() || listed.contains(it.key()))
            chats.insert(it.key(), it.value());
    QSaveFile f(m_seenFile);
    if (!f.open(QIODevice::WriteOnly))
        return;
    f.write(QJsonDocument(QJsonObject{{"since", m_seenSince}, {"chats", chats}}).toJson(QJsonDocument::Compact));
    f.commit();
}

void Sessions::markSeen(const QString &id) {
    const QVariantMap found = find(id);
    if (found.isEmpty())
        return;
    // Marked as of the log's last write, so a reply that lands later is
    // still new.
    const qint64 at = found.value("updatedMs").toLongLong();
    if (m_seen.value(id) >= at)
        return;
    m_seen.insert(id, at);
    saveSeen();
    // Update the list now rather than at the next poll.
    int needsYou = 0;
    for (QVariant &v : m_sessions) {
        QVariantMap map = v.toMap();
        if (map.value("id").toString() == id && map.value("unread").toBool()) {
            map["unread"] = false;
            map["needsYou"] = map.value("state").toString() == "waiting";
            v = map;
        }
        needsYou += map.value("needsYou").toBool();
    }
    m_needsYou = needsYou;
    emit changed();
}

QVariantList Sessions::agentsOf(const QFileInfo &session, qint64 now) {
    // Claude Code keeps a chat's helper agents beside it, in
    // <project>/<session id>/subagents/agent-<id>.jsonl, each with a small
    // .meta.json holding the task's description, model and whether it is done.
    const QDir dir(session.absolutePath() + "/" + session.completeBaseName() + "/subagents");
    if (!dir.exists())
        return {};
    QList<QFileInfo> logs = dir.entryInfoList({"agent-*.jsonl"}, QDir::Files);
    // Oldest first, the order they were started in.
    std::sort(logs.begin(), logs.end(), [](const QFileInfo &a, const QFileInfo &b) {
        return a.birthTime().isValid() && b.birthTime().isValid() ? a.birthTime() < b.birthTime()
                                                                  : a.lastModified() < b.lastModified();
    });
    QVariantList agents;
    for (const QFileInfo &log : std::as_const(logs)) {
        const QString base = log.completeBaseName();  // agent-<id>
        QVariantMap meta;
        QFile metaFile(log.absolutePath() + "/" + base + ".meta.json");
        if (metaFile.open(QIODevice::ReadOnly))
            meta = QJsonDocument::fromJson(metaFile.readAll()).object().toVariantMap();
        const qint64 mtime = log.lastModified().toMSecsSinceEpoch();
        const bool finished = meta.value("finished").toBool();
        QString title = meta.value("description").toString().trimmed();
        if (title.isEmpty())
            title = tr("Helper agent");
        agents << QVariantMap{
            {"id", base.mid(6)},
            {"file", log.absoluteFilePath()},
            {"title", title},
            {"agentType", meta.value("agentType").toString()},
            {"model", meta.value("model").toString()},
            {"finished", finished},
            {"updatedMs", mtime},
            // Still working: not marked done and written to recently.
            {"live", !finished && now - mtime < 2 * 60 * 1000},
        };
    }
    return agents;
}

QVariantMap Sessions::find(const QString &id) const {
    for (const QVariant &v : m_sessions) {
        const QVariantMap map = v.toMap();
        if (map.value("id").toString() == id)
            return map;
    }
    return {};
}

bool Sessions::isOurs(qint64 pid) const {
    return Activity::runsUnder(pid, m_self, Activity::parentPid);
}

bool Sessions::openInTerminal(const QString &id) const {
    if (id.isEmpty())
        return false;
    bool known = false;
    const auto running = Activity::liveSessions(m_liveDir, &known, [this](qint64 pid) { return isOurs(pid); });
    const auto found = running.constFind(id);
    return found != running.cend() && !found.value().ours;
}
