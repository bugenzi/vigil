#include "chat.h"

#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QStandardPaths>
#include <QTimer>

Chat::Chat(QObject *parent, const QString &claude)
    : QObject(parent), m_claude(claude.isEmpty() ? findClaude() : claude) {
    connect(&m_process, &QProcess::readyReadStandardOutput, this, [this] {
        m_buffer += m_process.readAllStandardOutput();
        int start = 0;
        for (int nl; (nl = m_buffer.indexOf('\n', start)) >= 0; start = nl + 1)
            consumeEvent(m_buffer.mid(start, nl - start));
        m_buffer.remove(0, start);
    });
    connect(&m_process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError e) {
        // Only a failed start needs handling here; crashes arrive via finished().
        if (e == QProcess::FailedToStart) {
            setError(tr("Claude Code could not be started."));
            setStatus({});
            emit runningChanged();
            emit finished(false);
        }
    });
    connect(&m_process, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
        if (!m_buffer.trimmed().isEmpty())
            consumeEvent(m_buffer);
        m_buffer.clear();
        const bool stopped = m_stopping;
        const bool ok = status == QProcess::NormalExit && code == 0 && m_error.isEmpty() && !stopped;
        if (!ok && m_error.isEmpty() && !stopped) {
            const QString err = QString::fromUtf8(m_process.readAllStandardError()).trimmed();
            setError(err.isEmpty() ? tr("Claude Code stopped unexpectedly.") : err.right(400));
        }
        setStatus({});
        emit runningChanged();
        emit finished(ok);
        // Like the CLI, messages typed while Claude worked go out in order
        // once it is done. After a stop or an error they wait, so the user
        // decides whether they still make sense.
        const bool steering = m_steering;
        m_steering = false;
        if ((ok || steering) && !m_queue.isEmpty())
            startNext();
    });
}

Chat::~Chat() {
    if (m_process.state() != QProcess::NotRunning) {
        m_process.disconnect(this);
        m_process.kill();
        m_process.waitForFinished(1000);
    }
}

bool Chat::running() const { return m_process.state() != QProcess::NotRunning; }

void Chat::setPermissionMode(const QString &mode) {
    if (mode == m_permissionMode)
        return;
    m_permissionMode = mode;
    emit settingsChanged();
}

void Chat::setModel(const QString &model) {
    if (model == m_model)
        return;
    m_model = model;
    emit settingsChanged();
}

void Chat::setEffort(const QString &effort) {
    if (effort == m_effort)
        return;
    m_effort = effort;
    emit settingsChanged();
}

void Chat::setPlainWords(bool on) {
    if (on == m_plainWords)
        return;
    m_plainWords = on;
    emit settingsChanged();
}

QString Chat::plainWordsPrompt() {
    return QStringLiteral(
        "The user is dyslexic. Write replies in short, plain sentences and common words. "
        "Put the answer first. Use short lists instead of long paragraphs. "
        "Keep code, file names and commands exact.");
}

void Chat::setStatus(const QString &status) {
    if (status == m_status)
        return;
    m_status = status;
    emit statusChanged();
}

void Chat::setError(const QString &error) {
    if (error == m_error)
        return;
    m_error = error;
    emit errorChanged();
}

QString Chat::findClaude() {
    const QString onPath = QStandardPaths::findExecutable("claude");
    if (!onPath.isEmpty())
        return onPath;
    const QString home = QDir::homePath();
    const QStringList candidates = {home + "/.local/bin/claude", home + "/.claude/local/claude",
                                    home + "/.local/share/mise/shims/claude",
                                    home + "/.local/share/mise/installs/claude/latest/claude"};
    for (const QString &c : candidates) {
        const QFileInfo fi(c);
        if (fi.isFile() && fi.isExecutable())
            return c;
    }
    return {};
}

QStringList Chat::arguments(const QString &sessionId, const QString &text) const {
    QStringList args = {"-p", text, "--output-format", "stream-json", "--verbose",
                        "--permission-mode", m_permissionMode};
    if (!sessionId.isEmpty())
        args << "--resume" << sessionId;
    if (!m_model.isEmpty())
        args << "--model" << m_model;
    if (!m_effort.isEmpty())
        args << "--effort" << m_effort;
    if (m_plainWords)
        args << "--append-system-prompt" << plainWordsPrompt();
    return args;
}

void Chat::send(const QString &sessionId, const QString &cwd, const QString &text) {
    if (text.trimmed().isEmpty())
        return;
    m_queue.append({sessionId, cwd, text});
    emit queueChanged();
    if (!running())
        startNext();
}

QStringList Chat::queued() const {
    QStringList texts;
    for (const Pending &p : m_queue)
        texts << p.text;
    return texts;
}

void Chat::removeQueued(int index) {
    if (index < 0 || index >= m_queue.size())
        return;
    m_queue.removeAt(index);
    emit queueChanged();
}

void Chat::clearQueue() {
    if (m_queue.isEmpty())
        return;
    m_queue.clear();
    emit queueChanged();
}

void Chat::sendQueued() {
    if (!running() && !m_queue.isEmpty())
        startNext();
}

void Chat::startNext() {
    Pending next = m_queue.takeFirst();
    emit queueChanged();
    // A message queued while a brand-new chat was starting belongs to that
    // chat, whose id only became known from the stream.
    if (next.sessionId.isEmpty())
        next.sessionId = m_startedSession;
    start(next.sessionId, next.cwd, next.text);
}

void Chat::putBack(const QString &text) {
    m_queue.prepend({m_startedSession, m_cwd, text});
    emit queueChanged();
}

void Chat::start(const QString &sessionId, const QString &cwd, const QString &text) {
    setError({});
    m_startedSession = sessionId;
    m_cwd = cwd;
    if (m_claude.isEmpty()) {
        setError(tr("Claude Code was not found. Install it, then restart Vigil."));
        emit sendFailed(text);
        return;
    }
    if (cwd.isEmpty() || !QFileInfo(cwd).isDir()) {
        setError(tr("This chat's folder no longer exists."));
        emit sendFailed(text);
        return;
    }
    // The one place a chat is resumed, so every way in (the box, quick
    // replies, the board, Tell it now, the queue) obeys the same rule.
    if (!sessionId.isEmpty() && m_liveCheck && m_liveCheck(sessionId)) {
        setError(openInTerminalError());
        emit sendFailed(text);
        return;
    }
    m_buffer.clear();
    m_stopping = false;
    m_process.setWorkingDirectory(cwd);
    m_startedAt = QDateTime::currentMSecsSinceEpoch();
    m_process.start(m_claude, arguments(sessionId, text));
    // Claude waits on stdin when it is a pipe, so close it right away.
    m_process.closeWriteChannel();
    setStatus(tr("Thinking…"));
    emit runningChanged();
}

QString Chat::openInTerminalError() {
    return tr("This chat is open in a terminal. Answer there.");
}

void Chat::stop() {
    if (!running())
        return;
    m_stopping = true;
    m_process.terminate();
    QTimer::singleShot(2000, &m_process, [this] {
        if (m_process.state() != QProcess::NotRunning)
            m_process.kill();
    });
}

void Chat::steer(const QString &sessionId, const QString &cwd, const QString &text) {
    if (text.trimmed().isEmpty())
        return;
    if (!running()) {
        send(sessionId, cwd, text);
        return;
    }
    m_queue.prepend({sessionId.isEmpty() ? m_startedSession : sessionId, cwd.isEmpty() ? m_cwd : cwd, text});
    emit queueChanged();
    m_steering = true;
    stop();
}

void Chat::consumeEvent(const QByteArray &line) {
    if (line.trimmed().isEmpty())
        return;
    const QJsonObject obj = QJsonDocument::fromJson(line).object();
    const QString type = obj.value("type").toString();

    if (type == "system") {
        if (obj.value("subtype").toString() == "init" && !obj.value("session_id").toString().isEmpty()) {
            m_startedSession = obj.value("session_id").toString();
            emit sessionStarted(m_startedSession);
        }
    } else if (type == "assistant") {
        const QJsonArray blocks = obj.value("message").toObject().value("content").toArray();
        for (const QJsonValue &v : blocks) {
            const QJsonObject b = v.toObject();
            const QString bt = b.value("type").toString();
            if (bt == "text") {
                setStatus(tr("Writing a reply…"));
            } else if (bt == "thinking") {
                setStatus(tr("Thinking…"));
            } else if (bt == "tool_use") {
                const QString name = b.value("name").toString();
                const QJsonObject in = b.value("input").toObject();
                const QString path = in.value("file_path").toString().isEmpty()
                                         ? in.value("notebook_path").toString()
                                         : in.value("file_path").toString();
                const QString file = QFileInfo(path).fileName();
                if (name == "Edit" || name == "Write" || name == "MultiEdit" || name == "NotebookEdit") {
                    setStatus(tr("Editing %1").arg(file));
                } else if (name == "Bash") {
                    QString cmd = in.value("command").toString().trimmed().section('\n', 0, 0);
                    if (cmd.size() > 60)
                        cmd = cmd.left(59) + QStringLiteral("…");
                    setStatus(tr("Running %1").arg(cmd));
                } else if (name == "Read") {
                    setStatus(tr("Reading %1").arg(file));
                } else if (name == "Grep" || name == "Glob") {
                    setStatus(tr("Searching for %1").arg(in.value("pattern").toString()));
                } else {
                    setStatus(tr("Using %1").arg(name));
                }
            }
        }
    } else if (type == "result") {
        if (obj.value("is_error").toBool()) {
            const QString msg = obj.value("result").toString().trimmed();
            setError(msg.isEmpty() ? tr("Claude Code reported an error.") : msg.left(400));
        }
    }
}
