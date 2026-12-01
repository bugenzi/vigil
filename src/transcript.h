#pragma once

#include <QAbstractListModel>
#include <QDateTime>
#include <QFileSystemWatcher>
#include <QHash>
#include <QTimer>

// One Claude Code chat, read from its .jsonl and followed live as lines are
// appended. Each row is one thing to show in the chat pane. Tool results are
// folded into the row of the tool call they answer (matched by tool_use_id).
// Sub-agent lines (isSidechain) and bookkeeping lines are skipped.
class Transcript : public QAbstractListModel {
    Q_OBJECT
    Q_PROPERTY(QString file READ file NOTIFY loaded)
    Q_PROPERTY(QString sessionId READ sessionId NOTIFY loaded)
    // The folder the chat runs in (newest "cwd" seen), or "".
    Q_PROPERTY(QString cwd READ cwd NOTIFY cwdChanged)
    Q_PROPERTY(QString title READ title NOTIFY titleChanged)
    // Absolute paths of files changed by Edit/MultiEdit/Write/NotebookEdit
    // calls in this chat, in first-touched order.
    Q_PROPERTY(QStringList touchedFiles READ touchedFiles NOTIFY touchedFilesChanged)
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)
    // The work log: what Claude changed in this chat, independent of git.
    // One map per file touched by Edit/MultiEdit/Write/NotebookEdit, the
    // most recently touched first:
    //   path        absolute path
    //   name        file name
    //   dir         directory relative to cwd when inside it ("src/ui", ""
    //               at the top), else the absolute directory with $HOME as "~"
    //   edits       int, number of edit/write calls on this file
    //   created     bool, the first call on this file was a Write
    //   failed      int, how many of those calls came back as errors
    //   lastMs      qint64, time of the newest call (ms since epoch)
    //   lastReason  the reason of the newest call (see ReasonRole)
    //   active      bool, the newest call has no result yet (being edited)
    Q_PROPERTY(QVariantList fileSummary READ fileSummary NOTIFY workChanged)
    // Claude's newest to-do list (from the latest TodoWrite call), in order:
    //   content, activeForm (present-tense text), status
    //   ("pending" | "in_progress" | "completed")
    Q_PROPERTY(QVariantList todos READ todos NOTIFY workChanged)
    // Absolute path of the file whose edit is in flight right now, or "".
    Q_PROPERTY(QString activeFile READ activeFile NOTIFY workChanged)

public:
    enum Role {
        KindRole = Qt::UserRole + 1, // "user" | "assistant" | "thinking" | "tool" | "notice"
        TextRole,        // user/assistant/thinking text (markdown as-is); notice text
        TimeRole,        // QDateTime of the line
        ToolRole,        // tool name ("Edit", "Bash", ...) for kind "tool"
        SummaryRole,     // one line: the command, path, pattern or description
        FilePathRole,    // absolute file path for file tools, else ""
        OldTextRole,     // Edit: old_string; MultiEdit: edits joined by "\n…\n"
        NewTextRole,     // Edit: new_string; Write: content (first 4000 chars)
        ResultRole,      // tool result text, first 3000 chars, "" until it arrives
        IsErrorRole,     // bool, the tool result was an error
        DoneRole,        // bool, the tool result has arrived
        UuidRole,
        // Why: Claude's newest text (assistant "text" block) before this
        // tool call within the same turn (reset by each real user message),
        // first 600 chars, "" when Claude said nothing first.
        ReasonRole
    };
    Q_ENUM(Role)

    explicit Transcript(QObject *parent = nullptr);

    QString file() const { return m_file; }
    QString sessionId() const { return m_sessionId; }
    QString cwd() const { return m_cwd; }
    QString title() const { return m_title; }
    QStringList touchedFiles() const { return m_touched; }
    QVariantList fileSummary() const;
    QVariantList todos() const { return m_todos; }
    QString activeFile() const;

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    // Loads a .jsonl (resetting the model) and follows it. Empty clears.
    Q_INVOKABLE void load(const QString &file);
    // Returns row `row` as a map keyed by role name (for QML convenience).
    Q_INVOKABLE QVariantMap get(int row) const;
    // Every edit/write call on one file, oldest first:
    //   row (int, model row), timeMs, tool, reason, oldText, newText,
    //   done, isError, result
    Q_INVOKABLE QVariantList fileEdits(const QString &path) const;

    // Parses one JSON line and appends/updates rows. Public for tests.
    void consumeLine(const QByteArray &line);

signals:
    void loaded();
    void cwdChanged();
    void titleChanged();
    void touchedFilesChanged();
    void countChanged();
    // Any change to fileSummary, todos or activeFile.
    void workChanged();

private:
    void readMore();

    struct Row {
        QString kind, text, tool, summary, filePath, oldText, newText, result, uuid, toolUseId, reason;
        QDateTime time;
        bool isError = false, done = false;
    };
    QList<Row> m_rows;
    QHash<QString, int> m_toolRows; // tool_use_id -> row
    QString m_file, m_sessionId, m_cwd, m_title;
    QStringList m_touched;
    QVariantList m_todos;
    QString m_lastReason; // newest assistant text in the current turn
    qint64 m_offset = 0;
    QByteArray m_partial;
    // True while load() reads the whole file, so rows are added with one
    // model reset instead of a signal per row.
    bool m_bulk = false;
    QFileSystemWatcher m_watcher;
    QTimer m_poll;
};
