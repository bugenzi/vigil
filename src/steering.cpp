#include "steering.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QVariantMap>

namespace {

// A note older than this is dropped: the moment it was meant for has passed.
constexpr qint64 kNoteLifeMs = 15 * 60 * 1000;
const char *kFlag = "--steer-hook";

bool validId(const QString &id) {
    static const QRegularExpression re("^[0-9A-Za-z-]{8,64}$");
    return re.match(id).hasMatch();
}

QString homeSettings() { return QDir::homePath() + "/.claude/settings.json"; }

} // namespace

Steering::Steering(QObject *parent, const QString &settingsFile, const QString &noteDir, const QString &hookCommand)
    : QObject(parent),
      m_settings(settingsFile.isEmpty() ? homeSettings() : settingsFile),
      m_notes(noteDir.isEmpty() ? defaultNoteDir() : noteDir),
      m_command(hookCommand.isEmpty() ? hookCommandFor(QFileInfo("/proc/self/exe").canonicalFilePath()) : hookCommand) {}

QString Steering::defaultNoteDir() {
    QString state = qEnvironmentVariable("XDG_STATE_HOME");
    if (state.isEmpty())
        state = QDir::homePath() + "/.local/state";
    return state + "/vigil/steer";
}

QString Steering::hookCommandFor(const QString &binary) {
    // Quoted, so a path with a space still runs.
    return "\"" + binary + "\" " + kFlag;
}

bool Steering::isOurs(const QString &command) const { return command.contains(kFlag); }

bool Steering::installed() const {
    QFile f(m_settings);
    if (!f.open(QIODevice::ReadOnly))
        return false;
    const QJsonArray groups = QJsonDocument::fromJson(f.readAll()).object().value("hooks").toObject().value("PreToolUse").toArray();
    for (const QJsonValue &g : groups)
        for (const QJsonValue &h : g.toObject().value("hooks").toArray())
            if (isOurs(h.toObject().value("command").toString()))
                return true;
    return false;
}

bool Steering::install() {
    m_error.clear();
    QJsonObject root;
    QFile in(m_settings);
    if (in.exists()) {
        if (!in.open(QIODevice::ReadOnly)) {
            m_error = tr("Could not read %1.").arg(m_settings);
            emit changed();
            return false;
        }
        const QByteArray data = in.readAll();
        in.close();
        QJsonParseError parse;
        const QJsonDocument doc = QJsonDocument::fromJson(data, &parse);
        // Never rewrite a file we can't fully read: it would lose settings.
        if (!data.trimmed().isEmpty() && (parse.error != QJsonParseError::NoError || !doc.isObject())) {
            m_error = tr("%1 isn't valid JSON, so Vigil left it alone.").arg(m_settings);
            emit changed();
            return false;
        }
        root = doc.object();
        const QString backup = m_settings + ".vigil-backup";
        if (!QFile::exists(backup))
            QFile::copy(m_settings, backup);
    }
    if (installed()) {
        emit changed();
        return true;
    }
    QJsonObject hooks = root.value("hooks").toObject();
    QJsonArray pre = hooks.value("PreToolUse").toArray();
    pre.append(QJsonObject{{"matcher", "*"},
                           {"hooks", QJsonArray{QJsonObject{{"type", "command"}, {"command", m_command}, {"timeout", 5}}}}});
    hooks.insert("PreToolUse", pre);
    root.insert("hooks", hooks);

    QDir().mkpath(QFileInfo(m_settings).path());
    QSaveFile out(m_settings);
    if (!out.open(QIODevice::WriteOnly) || out.write(QJsonDocument(root).toJson(QJsonDocument::Indented)) < 0 || !out.commit()) {
        m_error = tr("Could not write %1.").arg(m_settings);
        emit changed();
        return false;
    }
    emit changed();
    return true;
}

bool Steering::uninstall() {
    m_error.clear();
    QFile in(m_settings);
    if (!in.open(QIODevice::ReadOnly)) {
        emit changed();
        return true;
    }
    const QJsonDocument doc = QJsonDocument::fromJson(in.readAll());
    in.close();
    if (!doc.isObject()) {
        m_error = tr("%1 isn't valid JSON, so Vigil left it alone.").arg(m_settings);
        emit changed();
        return false;
    }
    QJsonObject root = doc.object();
    QJsonObject hooks = root.value("hooks").toObject();
    QJsonArray kept;
    // Only our own hook goes; any other hook in the same group stays.
    for (const QJsonValue &g : hooks.value("PreToolUse").toArray()) {
        QJsonObject group = g.toObject();
        QJsonArray rest;
        for (const QJsonValue &h : group.value("hooks").toArray())
            if (!isOurs(h.toObject().value("command").toString()))
                rest.append(h);
        if (rest.isEmpty())
            continue;
        group.insert("hooks", rest);
        kept.append(group);
    }
    if (kept.isEmpty())
        hooks.remove("PreToolUse");
    else
        hooks.insert("PreToolUse", kept);
    if (hooks.isEmpty())
        root.remove("hooks");
    else
        root.insert("hooks", hooks);
    QSaveFile out(m_settings);
    if (!out.open(QIODevice::WriteOnly) || out.write(QJsonDocument(root).toJson(QJsonDocument::Indented)) < 0 || !out.commit()) {
        m_error = tr("Could not write %1.").arg(m_settings);
        emit changed();
        return false;
    }
    emit changed();
    return true;
}

bool Steering::writeNote(const QString &sessionId, const QString &action, const QString &message) {
    if (!validId(sessionId))
        return false;
    QDir().mkpath(m_notes);
    QSaveFile f(m_notes + "/" + sessionId + ".json");
    if (!f.open(QIODevice::WriteOnly))
        return false;
    f.write(QJsonDocument(QJsonObject{{"action", action}, {"message", message},
                                      {"at", QDateTime::currentMSecsSinceEpoch()}}).toJson(QJsonDocument::Compact));
    return f.commit();
}

bool Steering::stop(const QString &sessionId) { return writeNote(sessionId, "stop", {}); }

bool Steering::steer(const QString &sessionId, const QString &message) {
    return !message.trimmed().isEmpty() && writeNote(sessionId, "steer", message.trimmed());
}

QVariantMap Steering::pending(const QString &sessionId) const {
    if (!validId(sessionId))
        return {};
    QFile f(m_notes + "/" + sessionId + ".json");
    if (!f.open(QIODevice::ReadOnly))
        return {};
    const QVariantMap note = QJsonDocument::fromJson(f.readAll()).object().toVariantMap();
    if (QDateTime::currentMSecsSinceEpoch() - note.value("at").toLongLong() > kNoteLifeMs)
        return {};
    return note;
}

void Steering::cancel(const QString &sessionId) {
    if (validId(sessionId))
        QFile::remove(m_notes + "/" + sessionId + ".json");
}

int Steering::runHook(const QByteArray &input, const QString &noteDir, QString *reason) {
    const QJsonObject in = QJsonDocument::fromJson(input).object();
    const QString id = in.value("session_id").toString();
    if (!validId(id))
        return 0;
    const QString path = noteDir + "/" + id + ".json";
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return 0;  // the usual case: no note, nothing to do
    const QJsonObject note = QJsonDocument::fromJson(f.readAll()).object();
    f.close();
    // One note, one stop: take it away first so it never fires twice.
    QFile::remove(path);
    if (QDateTime::currentMSecsSinceEpoch() - note.value("at").toInteger() > kNoteLifeMs)
        return 0;
    const QString message = note.value("message").toString().trimmed();
    if (note.value("action").toString() == "steer" && !message.isEmpty()) {
        *reason = QStringLiteral("The user changed course from Vigil while you worked. Don't run this tool. "
                                 "Do this instead:\n\n%1").arg(message);
    } else {
        *reason = QStringLiteral("The user pressed Stop in Vigil. Stop now: don't run any more tools. "
                                 "Say in one or two short sentences where you got to, then wait for their next message.");
    }
    return 2;
}
