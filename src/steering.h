#pragma once

#include <QObject>
#include <QString>
#include <QVariantMap>

// Stop or steer a Claude Code chat that runs in a terminal, where Vigil
// doesn't own the process.
//
// It works through a Claude Code hook. Once you turn it on, Vigil adds one
// PreToolUse hook to ~/.claude/settings.json that runs `vigil --steer-hook`
// before every tool call. The hook looks for a note Vigil left for that
// chat (in ~/.local/state/vigil/steer/<session id>.json). With no note it
// exits at once and nothing changes. With one, it deletes the note and
// exits 2, which blocks that tool call and hands the note to Claude as the
// reason: "Stop", or "Do this instead".
//
// Turning it off removes exactly that hook and nothing else. Claude Code
// reads hooks when a chat starts, so it works for chats started after it
// is turned on.
class Steering : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool installed READ installed NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)

public:
    // Tests pass their own settings file, note folder and hook command.
    explicit Steering(QObject *parent = nullptr, const QString &settingsFile = {}, const QString &noteDir = {},
                      const QString &hookCommand = {});

    bool installed() const;
    QString error() const { return m_error; }

    // Adds or removes the hook. A copy of the settings file is kept beside
    // it (settings.json.vigil-backup) before the first change.
    Q_INVOKABLE bool install();
    Q_INVOKABLE bool uninstall();

    // Leaves a note for the chat's next tool call.
    Q_INVOKABLE bool stop(const QString &sessionId);
    Q_INVOKABLE bool steer(const QString &sessionId, const QString &message);
    // A note not yet picked up: {action, message, at}, or empty.
    Q_INVOKABLE QVariantMap pending(const QString &sessionId) const;
    Q_INVOKABLE void cancel(const QString &sessionId);

    // The hook itself: reads Claude Code's PreToolUse input, and returns the
    // exit code (0 or 2) with the message for Claude in `reason`. Static and
    // free of Qt's GUI, so `vigil --steer-hook` answers in milliseconds.
    static int runHook(const QByteArray &input, const QString &noteDir, QString *reason);
    static QString defaultNoteDir();
    static QString hookCommandFor(const QString &binary);

signals:
    void changed();

private:
    bool writeNote(const QString &sessionId, const QString &action, const QString &message);
    bool isOurs(const QString &command) const;

    QString m_settings, m_notes, m_command, m_error;
};
