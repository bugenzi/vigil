#pragma once

#include <QFileInfo>
#include <QFileSystemWatcher>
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
    Q_PROPERTY(QVariantList sessions READ sessions NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)

public:
    explicit Sessions(const QString &projectsDir = {}, QObject *parent = nullptr);

    QVariantList sessions() const { return m_sessions; }
    QString error() const { return m_error; }
    Q_INVOKABLE void refresh();
    // Returns the map for one id, or an empty map.
    Q_INVOKABLE QVariantMap find(const QString &id) const;
    // A chat's helper agents, read from <id>/subagents beside its log;
    // public for tests.
    static QVariantList agentsOf(const QFileInfo &session, qint64 now);

signals:
    void changed();

private:
    QString m_dir;
    QVariantList m_sessions;
    QString m_error;
    QFileSystemWatcher m_watcher;
    QTimer m_debounce, m_poll;
};
