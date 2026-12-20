#pragma once

#include <QObject>
#include <QString>
#include <QTimer>
#include <QVariantMap>

// Stop, steer and answer Claude Code chats that Vigil doesn't run itself,
// such as chats in a terminal.
//
// It works through two Claude Code hooks, added together when you turn it
// on (Aa → Terminal chats) and removed together when you turn it off:
//
// - PreToolUse runs `vigil --steer-hook` before every tool call. It looks
//   for a note Vigil left for that chat (<state>/steer/<session>.json).
//   With none it exits at once. With one, it deletes the note and exits 2,
//   which blocks the tool call and hands the note to Claude: "Stop", or
//   "Do this instead".
//
// - PermissionRequest runs `vigil --permission-hook` when Claude asks to
//   run something. Only while Vigil is open (it writes <state>/alive every
//   few seconds), the hook puts the request in <state>/ask/<session>.json
//   and waits up to a minute for your Allow or Deny from a card. Nothing is
//   ever allowed without your click. With no answer, or Vigil closed, the
//   hook says nothing and Claude Code asks in its terminal as usual.
//
// Claude Code reads hooks when a chat starts, so this works for chats
// started after it is turned on.
class Steering : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool installed READ installed NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    // Permission requests waiting for you, by session id. Each:
    //   request (an id), tool, words ("Running rm -rf build"), detail (the
    //   full command or path), at and until (ms since the epoch: after
    //   `until` the terminal asks instead).
    Q_PROPERTY(QVariantMap requests READ requests NOTIFY requestsChanged)

public:
    // Tests pass their own settings file, note folder (its parent is the
    // state folder) and hook command.
    explicit Steering(QObject *parent = nullptr, const QString &settingsFile = {}, const QString &noteDir = {},
                      const QString &hookCommand = {});

    bool installed() const;
    QString error() const { return m_error; }
    QVariantMap requests() const { return m_requests; }

    // Adds or removes both hooks. A copy of the settings file is kept
    // beside it (settings.json.vigil-backup) before the first change.
    Q_INVOKABLE bool install();
    Q_INVOKABLE bool uninstall();

    // Leaves a note for the chat's next tool call.
    Q_INVOKABLE bool stop(const QString &sessionId);
    Q_INVOKABLE bool steer(const QString &sessionId, const QString &message);
    // A note not yet picked up: {action, message, at}, or empty.
    Q_INVOKABLE QVariantMap pending(const QString &sessionId) const;
    Q_INVOKABLE void cancel(const QString &sessionId);

    // Answers the chat's waiting permission request. A deny can carry your
    // words for Claude. Returns false when nothing is waiting any more.
    Q_INVOKABLE bool allow(const QString &sessionId);
    Q_INVOKABLE bool deny(const QString &sessionId, const QString &message = {});

    // Tells the permission hook Vigil is open, every few seconds, and
    // watches for requests. The app calls this; tests don't.
    void startHeartbeat();
    Q_INVOKABLE void refreshRequests();

    // The hooks themselves. Static and free of Qt's GUI, so `vigil
    // --steer-hook` and `vigil --permission-hook` answer quickly.
    //
    // PreToolUse: returns the exit code (0 or 2) and the message in `reason`.
    static int runHook(const QByteArray &input, const QString &noteDir, QString *reason);
    // PermissionRequest: returns the JSON to print (empty for "ask in the
    // terminal"). Waits up to `waitMs` for an answer.
    static QByteArray runPermissionHook(const QByteArray &input, const QString &stateDir, int waitMs = 60000,
                                        int pollMs = 200);
    static QString defaultStateDir();
    static QString defaultNoteDir();
    static QString hookCommandFor(const QString &binary);

signals:
    void changed();
    void requestsChanged();

private:
    bool writeNote(const QString &sessionId, const QString &action, const QString &message);
    bool answer(const QString &sessionId, const QString &behavior, const QString &message);
    bool isOurs(const QString &command) const;
    bool hasHook(const QString &event) const;
    QString permissionCommand() const;

    QString m_settings, m_notes, m_state, m_command, m_error;
    QVariantMap m_requests;
    QTimer m_heartbeat;
};
