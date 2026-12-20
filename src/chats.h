#pragma once

#include <QHash>
#include <QObject>

#include "chat.h"

// One Chat per conversation, like tabs in an editor: each has its own
// Claude process, queue, status and stop, so a reply running in one chat
// never holds up or swallows a message for another. The window talks to
// the open chat through `current`; the settings apply to every chat.
class Chats : public QObject {
    Q_OBJECT
    // Session id of the chat on screen, "" for a new chat not yet sent.
    Q_PROPERTY(QString current READ current WRITE setCurrent NOTIFY currentChanged)
    // The open chat's progress, as in Chat.
    Q_PROPERTY(bool running READ running NOTIFY currentStateChanged)
    Q_PROPERTY(QString status READ status NOTIFY currentStateChanged)
    Q_PROPERTY(QString error READ error NOTIFY currentStateChanged)
    Q_PROPERTY(QStringList queued READ queued NOTIFY currentStateChanged)
    // When the open chat's running reply started, in ms since the epoch.
    Q_PROPERTY(qint64 startedAt READ startedAt NOTIFY currentStateChanged)
    Q_PROPERTY(QString permissionMode READ permissionMode WRITE setPermissionMode NOTIFY settingsChanged)
    Q_PROPERTY(QString model READ model WRITE setModel NOTIFY settingsChanged)
    Q_PROPERTY(QString effort READ effort WRITE setEffort NOTIFY settingsChanged)
    Q_PROPERTY(bool plainWords READ plainWords WRITE setPlainWords NOTIFY settingsChanged)
    Q_PROPERTY(QString claudePath READ claudePath CONSTANT)
    // Session ids of every chat replying right now, open or not, so the
    // chat list and the Now page can say "Working" for chats run here.
    Q_PROPERTY(QStringList runningIds READ runningIds NOTIFY runningIdsChanged)

public:
    // `claude` overrides the executable (tests pass a fake script).
    explicit Chats(QObject *parent = nullptr, const QString &claude = {});

    QString current() const { return m_current; }
    void setCurrent(const QString &sessionId);
    bool running() const;
    QString status() const;
    QString error() const;
    QStringList queued() const;
    qint64 startedAt() const;
    QString permissionMode() const { return m_settings.permissionMode(); }
    void setPermissionMode(const QString &mode);
    QString model() const { return m_settings.model(); }
    void setModel(const QString &model);
    QString effort() const { return m_settings.effort(); }
    void setEffort(const QString &effort);
    bool plainWords() const { return m_settings.plainWords(); }
    void setPlainWords(bool on);
    QString claudePath() const { return m_claude; }
    QStringList runningIds() const;
    // Passed to every chat (see Chat::setLiveCheck).
    void setLiveCheck(Chat::LiveCheck check);

    // Sends into the chat `sessionId`, or starts a new one when it is "".
    // Further messages typed into that new chat before its id is known
    // join it rather than starting another.
    Q_INVOKABLE void send(const QString &sessionId, const QString &cwd, const QString &text);
    // The window moved to a fresh new chat. A new chat still starting keeps
    // going on its own, and the next message starts another.
    Q_INVOKABLE void newChat();
    // A fleet: starts one new chat per prompt in `cwd`, side by side, at
    // most three, each through your own claude. Blank prompts are skipped.
    // The window stays where it is; the chats show up on the board.
    // Returns how many started.
    Q_INVOKABLE int startMany(const QString &cwd, const QStringList &prompts);
    // These act on the open chat.
    Q_INVOKABLE void stop();
    // These act on any chat run here, open or not (from the board).
    Q_INVOKABLE void stopSession(const QString &sessionId);
    Q_INVOKABLE void steer(const QString &sessionId, const QString &cwd, const QString &text);
    Q_INVOKABLE void removeQueued(int index);
    Q_INVOKABLE void clearQueue();
    Q_INVOKABLE void sendQueued();

signals:
    void currentChanged();
    void currentStateChanged();
    void runningIdsChanged();
    void settingsChanged();
    // The new chat on screen got its id, so the window can open it.
    void sessionStarted(const QString &sessionId);
    // The open chat's reply ended.
    void finished(bool ok);
    // A message for the open chat could not start; its text goes back in
    // the box.
    void sendFailed(const QString &text);

private:
    Chat *open() const;
    Chat *create(const QString &key);
    void applySettings(Chat *chat) const;

    QString m_claude, m_current;
    Chat::LiveCheck m_liveCheck;
    // Holds the settings every chat copies.
    Chat m_settings;
    // Keyed by session id; a new chat goes by "new:N" until its id arrives.
    QHash<QString, Chat *> m_chats;
    // The new chat on screen while it waits for its id.
    QString m_draft;
    int m_drafts = 0;
};
