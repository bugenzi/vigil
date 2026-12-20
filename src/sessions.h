#pragma once

#include <QFileInfo>
#include <QFileSystemWatcher>
#include <QHash>
#include <QObject>
#include <QTimer>
#include <QVariantList>

// Lists Claude Code chats from ~/.claude/projects/<project>/<session>.jsonl,
// newest first, and refreshes when they change.
class Sessions : public QObject {
    Q_OBJECT
    // One map per chat, newest first (at most 300):
    //   id          session id (the file name without .jsonl)
    //   file        absolute path of the .jsonl
    //   cwd         the folder the chat ran in (from the log's "cwd"), or ""
    //   project     last path segment of cwd ("vigil"), or the folder name
    //   title       the newest "ai-title", else the first user prompt
    //               (one line, at most 80 chars), else "Untitled chat"
    //   updatedMs   qint64 file modification time, ms since epoch
    //   live        bool, modified within the last 2 minutes
    //   agents      the chat's helper agents (sub-agents), oldest first:
    //               id, file (their own .jsonl), title (the task's
    //               description), agentType, model, finished (bool),
    //               updatedMs, live (not finished and written to recently)
    //   state       "working", "waiting" (for you: a permission prompt or a
    //               question), "done" (finished its turn) or "idle"; read
    //               from the end of the log, for chats from the last week
    //   said        the last thing Claude wrote, on one line
    //   asked       the last thing you typed, on one line
    //   doing       the step in progress ("Editing app.ts"), or ""
    //   waitingFor  what a waiting terminal chat waits on, when it says
    //   unread      Claude finished after you last looked at the chat
    //   needsYou    waiting, or unread: it's your turn
    //   inTerminal  a claude process Vigil didn't start (a terminal, usually)
    //               still has the chat open, so Vigil must not resume it
    //   pid         that process, or 0
    //   recent      the last few steps, oldest first, "<id>\t<words>"
    //   recentTools the tool of each of those steps, in the same order
    Q_PROPERTY(QVariantList sessions READ sessions NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    // How many chats are waiting for you, and how many are working.
    Q_PROPERTY(int needsYouCount READ needsYouCount NOTIFY changed)
    Q_PROPERTY(int workingCount READ workingCount NOTIFY changed)

public:
    // `liveDir` holds Claude Code's records of running processes
    // (~/.claude/sessions); `seenFile` remembers when you last looked at
    // each chat. Tests pass their own.
    explicit Sessions(const QString &projectsDir = {}, QObject *parent = nullptr,
                      const QString &liveDir = {}, const QString &seenFile = {});

    QVariantList sessions() const { return m_sessions; }
    QString error() const { return m_error; }
    int needsYouCount() const { return m_needsYou; }
    int workingCount() const { return m_working; }
    Q_INVOKABLE void refresh();
    // You looked at this chat now, so what it said so far is read.
    Q_INVOKABLE void markSeen(const QString &id);
    // Returns the map for one id, or an empty map.
    Q_INVOKABLE QVariantMap find(const QString &id) const;
    // Read fresh, not from the last refresh: true while a claude process
    // that Vigil didn't start has the chat open. Then Vigil never runs
    // `claude --resume` on it, which would start a second copy.
    Q_INVOKABLE bool openInTerminal(const QString &id) const;
    // True for a pid Vigil started itself: it runs under Vigil's process.
    bool isOurs(qint64 pid) const;
    // A chat's helper agents, read from <id>/subagents beside its log;
    // public for tests.
    static QVariantList agentsOf(const QFileInfo &session, qint64 now);

signals:
    void changed();

private:
    void loadSeen();
    void saveSeen() const;

    QString m_dir, m_liveDir, m_seenFile;
    qint64 m_self = 0;
    QHash<QString, qint64> m_seen;
    // Chats that finished before Vigil first ran count as read.
    qint64 m_seenSince = 0;
    int m_needsYou = 0, m_working = 0;
    QVariantList m_sessions;
    QString m_error;
    QFileSystemWatcher m_watcher;
    QTimer m_debounce, m_poll;
};
