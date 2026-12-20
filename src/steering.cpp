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
#include <QThread>
#include <QUuid>
#include <QVariantMap>

#include "activity.h"

namespace {

// A note older than this is dropped: the moment it was meant for has passed.
constexpr qint64 kNoteLifeMs = 15 * 60 * 1000;
// Vigil counts as open while it wrote <state>/alive this recently.
constexpr qint64 kAliveMs = 10 * 1000;
const char *kSteerFlag = "--steer-hook";
const char *kAskFlag = "--permission-hook";

bool validId(const QString &id) {
    static const QRegularExpression re("^[0-9A-Za-z-]{8,64}$");
    return re.match(id).hasMatch();
}

QString homeSettings() { return QDir::homePath() + "/.claude/settings.json"; }

qint64 nowMs() { return QDateTime::currentMSecsSinceEpoch(); }

QJsonObject readJson(const QString &path) {
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(f.readAll()).object() : QJsonObject();
}

bool writeJson(const QString &path, const QJsonObject &obj) {
    QDir().mkpath(QFileInfo(path).path());
    QSaveFile f(path);
    if (!f.open(QIODevice::WriteOnly))
        return false;
    f.write(QJsonDocument(obj).toJson(QJsonDocument::Compact));
    return f.commit();
}

bool vigilOpen(const QString &state) {
    QFile f(state + "/alive");
    if (!f.open(QIODevice::ReadOnly))
        return false;
    return nowMs() - f.readAll().trimmed().toLongLong() < kAliveMs;
}

// The full command or path, for the card's detail line.
QString detailOf(const QJsonObject &input) {
    for (const char *key : {"command", "file_path", "notebook_path", "url", "pattern", "query"}) {
        const QString v = input.value(key).toString();
        if (!v.isEmpty())
            return v.left(400);
    }
    return {};
}

} // namespace

Steering::Steering(QObject *parent, const QString &settingsFile, const QString &noteDir, const QString &hookCommand)
    : QObject(parent),
      m_settings(settingsFile.isEmpty() ? homeSettings() : settingsFile),
      m_notes(noteDir.isEmpty() ? defaultNoteDir() : noteDir),
      m_state(QFileInfo(m_notes).absolutePath()),
      m_command(hookCommand.isEmpty() ? hookCommandFor(QFileInfo("/proc/self/exe").canonicalFilePath()) : hookCommand) {
    m_heartbeat.setInterval(3000);
    connect(&m_heartbeat, &QTimer::timeout, this, [this] {
        QDir().mkpath(m_state);
        QSaveFile f(m_state + "/alive");
        if (f.open(QIODevice::WriteOnly)) {
            f.write(QByteArray::number(nowMs()));
            f.commit();
        }
    });
}

QString Steering::defaultStateDir() {
    QString state = qEnvironmentVariable("XDG_STATE_HOME");
    if (state.isEmpty())
        state = QDir::homePath() + "/.local/state";
    return state + "/vigil";
}

QString Steering::defaultNoteDir() { return defaultStateDir() + "/steer"; }

QString Steering::hookCommandFor(const QString &binary) {
    // Quoted, so a path with a space still runs.
    return "\"" + binary + "\" " + kSteerFlag;
}

QString Steering::permissionCommand() const {
    QString c = m_command;
    return c.replace(kSteerFlag, kAskFlag);
}

bool Steering::isOurs(const QString &command) const {
    return command.contains(kSteerFlag) || command.contains(kAskFlag);
}

bool Steering::hasHook(const QString &event) const {
    const QJsonArray groups = readJson(m_settings).value("hooks").toObject().value(event).toArray();
    for (const QJsonValue &g : groups)
        for (const QJsonValue &h : g.toObject().value("hooks").toArray())
            if (isOurs(h.toObject().value("command").toString()))
                return true;
    return false;
}

bool Steering::installed() const { return hasHook("PreToolUse") && hasHook("PermissionRequest"); }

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
    const auto add = [&](const QString &event, const QString &command, int timeout) {
        if (hasHook(event))
            return;
        QJsonArray groups = hooks.value(event).toArray();
        groups.append(QJsonObject{{"matcher", "*"},
                                  {"hooks", QJsonArray{QJsonObject{{"type", "command"}, {"command", command},
                                                                   {"timeout", timeout}}}}});
        hooks.insert(event, groups);
    };
    add("PreToolUse", m_command, 5);
    // A minute of waiting for your answer, with room to spare.
    add("PermissionRequest", permissionCommand(), 90);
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
    // Only our own hooks go; any other hook, even in the same group, stays.
    for (const QString &event : {QStringLiteral("PreToolUse"), QStringLiteral("PermissionRequest")}) {
        QJsonArray kept;
        for (const QJsonValue &g : hooks.value(event).toArray()) {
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
            hooks.remove(event);
        else
            hooks.insert(event, kept);
    }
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

// ---- Stop and steer --------------------------------------------------------

bool Steering::writeNote(const QString &sessionId, const QString &action, const QString &message) {
    if (!validId(sessionId))
        return false;
    return writeJson(m_notes + "/" + sessionId + ".json",
                     QJsonObject{{"action", action}, {"message", message}, {"at", nowMs()}});
}

bool Steering::stop(const QString &sessionId) { return writeNote(sessionId, "stop", {}); }

bool Steering::steer(const QString &sessionId, const QString &message) {
    return !message.trimmed().isEmpty() && writeNote(sessionId, "steer", message.trimmed());
}

QVariantMap Steering::pending(const QString &sessionId) const {
    if (!validId(sessionId))
        return {};
    const QVariantMap note = readJson(m_notes + "/" + sessionId + ".json").toVariantMap();
    if (note.isEmpty() || nowMs() - note.value("at").toLongLong() > kNoteLifeMs)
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
    if (nowMs() - note.value("at").toInteger() > kNoteLifeMs)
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

// ---- Permission requests ---------------------------------------------------

QByteArray Steering::runPermissionHook(const QByteArray &input, const QString &stateDir, int waitMs, int pollMs) {
    const QJsonObject in = QJsonDocument::fromJson(input).object();
    const QString id = in.value("session_id").toString();
    // No Vigil to answer: say nothing, and the terminal asks as usual.
    if (!validId(id) || !vigilOpen(stateDir))
        return {};
    const QString ask = stateDir + "/ask/" + id + ".json";
    const QString answerPath = stateDir + "/answer/" + id + ".json";
    const QString request = QUuid::createUuid().toString(QUuid::WithoutBraces);
    const QString tool = in.value("tool_name").toString();
    const QJsonObject toolInput = in.value("tool_input").toObject();
    const qint64 until = nowMs() + waitMs;
    QFile::remove(answerPath);
    if (!writeJson(ask, QJsonObject{{"request", request},
                                    {"tool", tool},
                                    {"words", Activity::describeStep(tool, toolInput)},
                                    {"detail", detailOf(toolInput)},
                                    {"at", nowMs()},
                                    {"until", until}}))
        return {};

    QByteArray out;
    while (nowMs() < until) {
        const QJsonObject a = readJson(answerPath);
        // Only an answer to this very request counts.
        if (a.value("request").toString() == request) {
            const QString behavior = a.value("behavior").toString();
            QJsonObject decision;
            if (behavior == "allow") {
                decision = {{"behavior", "allow"}};
            } else if (behavior == "deny") {
                const QString words = a.value("message").toString().trimmed();
                decision = {{"behavior", "deny"},
                            {"message", words.isEmpty()
                                            ? QStringLiteral("The user denied this from Vigil.")
                                            : QStringLiteral("The user denied this from Vigil and wrote:\n\n%1").arg(words)}};
            }
            if (!decision.isEmpty())
                out = QJsonDocument(QJsonObject{{"hookSpecificOutput",
                                                 QJsonObject{{"hookEventName", "PermissionRequest"},
                                                             {"decision", decision}}}})
                          .toJson(QJsonDocument::Compact);
            break;
        }
        // Vigil closed while waiting: hand back to the terminal now.
        if (!vigilOpen(stateDir))
            break;
        QThread::msleep(pollMs);
    }
    QFile::remove(ask);
    QFile::remove(answerPath);
    return out;
}

void Steering::startHeartbeat() {
    m_heartbeat.start();
    QMetaObject::invokeMethod(&m_heartbeat, "timeout");
    auto *poll = new QTimer(this);
    poll->setInterval(700);
    connect(poll, &QTimer::timeout, this, &Steering::refreshRequests);
    poll->start();
}

void Steering::refreshRequests() {
    QVariantMap next;
    const QDir dir(m_state + "/ask");
    const qint64 now = nowMs();
    for (const QFileInfo &fi : dir.entryInfoList({"*.json"}, QDir::Files)) {
        const QString id = fi.completeBaseName();
        if (!validId(id))
            continue;
        const QVariantMap r = readJson(fi.absoluteFilePath()).toVariantMap();
        if (r.value("until").toLongLong() > now)
            next.insert(id, r);
    }
    if (next != m_requests) {
        m_requests = next;
        emit requestsChanged();
    }
}

bool Steering::answer(const QString &sessionId, const QString &behavior, const QString &message) {
    if (!validId(sessionId))
        return false;
    const QVariantMap r = readJson(m_state + "/ask/" + sessionId + ".json").toVariantMap();
    if (r.isEmpty() || r.value("until").toLongLong() <= nowMs())
        return false;
    const bool ok = writeJson(m_state + "/answer/" + sessionId + ".json",
                              QJsonObject{{"request", r.value("request").toString()},
                                          {"behavior", behavior},
                                          {"message", message.trimmed()}});
    // Gone from the card at once; the hook clears the files.
    m_requests.remove(sessionId);
    emit requestsChanged();
    return ok;
}

bool Steering::allow(const QString &sessionId) { return answer(sessionId, "allow", {}); }

bool Steering::deny(const QString &sessionId, const QString &message) { return answer(sessionId, "deny", message); }
