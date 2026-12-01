#include "sessions.h"

#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <algorithm>

namespace {

constexpr int kMaxSessions = 300;
constexpr qint64 kHeadBytes = 64 * 1024;

struct Info {
    qint64 mtime = 0, size = 0;
    QVariantMap map; // everything except "live", which depends on the clock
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

Sessions::Sessions(const QString &projectsDir, QObject *parent)
    : QObject(parent),
      m_dir(projectsDir.isEmpty() ? QDir::homePath() + "/.claude/projects" : projectsDir) {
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
    if (!root.exists()) {
        error = tr("No Claude Code chats found (%1 does not exist).").arg(m_dir);
    } else {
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
    QVariantList list;
    QHash<QString, Info> kept;
    for (const QFileInfo &fi : std::as_const(files)) {
        const QString path = fi.absoluteFilePath();
        const qint64 mtime = fi.lastModified().toMSecsSinceEpoch();
        Info info = cache().value(path);
        if (info.map.isEmpty() || info.mtime != mtime || info.size != fi.size())
            info = scan(fi);
        kept.insert(path, info);
        QVariantMap map = info.map;
        map["live"] = now - mtime < 2 * 60 * 1000;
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
        emit changed();
    }
}

QVariantMap Sessions::find(const QString &id) const {
    for (const QVariant &v : m_sessions) {
        const QVariantMap map = v.toMap();
        if (map.value("id").toString() == id)
            return map;
    }
    return {};
}
