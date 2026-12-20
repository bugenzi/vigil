#pragma once

#include <QObject>
#include <QProcess>
#include <functional>

// Sends a message to Claude Code without a terminal by running
// `claude -p --output-format stream-json --verbose [--resume <id>] ...` in
// the chat's folder. Claude writes the turn into the session's .jsonl, which
// Transcript is already following, so this class only tracks progress.
class Chat : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool running READ running NOTIFY runningChanged)
    // Short live status: "Thinking…", "Editing main.cpp", "Running git status".
    Q_PROPERTY(QString status READ status NOTIFY statusChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)
    // Passed as --permission-mode, like the CLI's Shift+Tab modes:
    // "auto" (default: Claude decides what is safe to run), "acceptEdits",
    // "plan" (read and plan only) or "bypassPermissions" (run anything).
    Q_PROPERTY(QString permissionMode READ permissionMode WRITE setPermissionMode NOTIFY settingsChanged)
    // "" (Claude's default), "sonnet", "opus" or "haiku". Passed as --model.
    Q_PROPERTY(QString model READ model WRITE setModel NOTIFY settingsChanged)
    // "" (Claude's default), "low", "medium", "high", "xhigh" or "max".
    // Passed as --effort.
    Q_PROPERTY(QString effort READ effort WRITE setEffort NOTIFY settingsChanged)
    // Asks Claude to answer in short, plain words, through
    // --append-system-prompt, for easier reading.
    Q_PROPERTY(bool plainWords READ plainWords WRITE setPlainWords NOTIFY settingsChanged)
    // Absolute path of the claude executable, or "" when not found.
    Q_PROPERTY(QString claudePath READ claudePath CONSTANT)
    // Messages sent while Claude was busy, oldest first, waiting their turn.
    Q_PROPERTY(QStringList queued READ queued NOTIFY queueChanged)

public:
    // `claude` overrides the executable (tests pass a fake script).
    explicit Chat(QObject *parent = nullptr, const QString &claude = {});
    ~Chat() override;

    bool running() const;
    // When the reply now running started, in ms since the epoch.
    qint64 startedAt() const { return m_startedAt; }
    QString status() const { return m_status; }
    QString error() const { return m_error; }
    QString permissionMode() const { return m_permissionMode; }
    void setPermissionMode(const QString &mode);
    QString model() const { return m_model; }
    void setModel(const QString &model);
    QString effort() const { return m_effort; }
    void setEffort(const QString &effort);
    bool plainWords() const { return m_plainWords; }
    void setPlainWords(bool on);
    // The instruction "Plain words" adds; public for tests.
    static QString plainWordsPrompt();
    QString claudePath() const { return m_claude; }

    // Finds claude on PATH, then in ~/.local/bin, ~/.claude/local, and mise's
    // shims and installs, since apps started from the launcher may not get
    // the shell's PATH.
    static QString findClaude();
    // Builds the argument list; public for tests.
    QStringList arguments(const QString &sessionId, const QString &text) const;

    QStringList queued() const;

    // Says whether a chat is open in a terminal (a claude process Vigil
    // didn't start). Such a chat is never resumed with `claude -p --resume`,
    // which would start a second copy beside the terminal's: the message
    // goes back (sendFailed) with an error instead.
    using LiveCheck = std::function<bool(const QString &sessionId)>;
    void setLiveCheck(LiveCheck check) { m_liveCheck = std::move(check); }
    // The error for that case, the same words the UI uses.
    static QString openInTerminalError();

    // `sessionId` empty starts a new chat. While Claude is busy the message
    // is queued and sent when the current reply finishes successfully.
    Q_INVOKABLE void send(const QString &sessionId, const QString &cwd, const QString &text);
    // Stops the current reply. Queued messages stay queued.
    Q_INVOKABLE void stop();
    // Change course mid-reply: stops the running reply and sends `text`
    // first, ahead of anything queued. When nothing runs it just sends.
    Q_INVOKABLE void steer(const QString &sessionId, const QString &cwd, const QString &text);
    Q_INVOKABLE void removeQueued(int index);
    Q_INVOKABLE void clearQueue();
    // Sends the next queued message now, after a stop or an error.
    Q_INVOKABLE void sendQueued();
    // Puts a message that could not start back at the head of the queue,
    // for a chat that is not on screen and so has no box to return it to.
    void putBack(const QString &text);

    // Handles one stream-json line; public for tests.
    void consumeEvent(const QByteArray &line);

signals:
    void runningChanged();
    void statusChanged();
    void errorChanged();
    void settingsChanged();
    // Emitted with the session id from the stream's init event, so the UI
    // can select a brand-new chat.
    void sessionStarted(const QString &sessionId);
    void finished(bool ok);
    void queueChanged();
    // A message could not even start (Claude missing, folder gone), so the
    // UI can put its text back in the box rather than lose it.
    void sendFailed(const QString &text);

private:
    struct Pending {
        QString sessionId, cwd, text;
    };
    void setStatus(const QString &status);
    void setError(const QString &error);
    void startNext();
    void start(const QString &sessionId, const QString &cwd, const QString &text);

    QString m_claude, m_status, m_error;
    QString m_permissionMode = QStringLiteral("auto");
    QString m_model;
    QString m_effort;
    bool m_plainWords = false;
    QProcess m_process;
    QByteArray m_buffer;
    // Set by stop(), so a user-requested stop finishes quietly, not as an error.
    bool m_steering = false;
    bool m_stopping = false;
    QList<Pending> m_queue;
    LiveCheck m_liveCheck;
    // The chat the last reply belongs to, learned from the init event when
    // it was a new chat, and the folder it ran in.
    qint64 m_startedAt = 0;
    QString m_startedSession, m_cwd;
};
