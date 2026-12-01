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
        UuidRole
    };
    Q_ENUM(Role)

    explicit Transcript(QObject *parent = nullptr);

    QString file() const { return m_file; }
    QString sessionId() const { return m_sessionId; }
    QString cwd() const { return m_cwd; }
    QString title() const { return m_title; }
    QStringList touchedFiles() const { return m_touched; }

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    // Loads a .jsonl (resetting the model) and follows it. Empty clears.
    Q_INVOKABLE void load(const QString &file);
    // Returns row `row` as a map keyed by role name (for QML convenience).
    Q_INVOKABLE QVariantMap get(int row) const;

    // Parses one JSON line and appends/updates rows. Public for tests.
    void consumeLine(const QByteArray &line);

signals:
    void loaded();
    void cwdChanged();
    void titleChanged();
    void touchedFilesChanged();
    void countChanged();

private:
    void readMore();

    struct Row {
        QString kind, text, tool, summary, filePath, oldText, newText, result, uuid, toolUseId;
        QDateTime time;
        bool isError = false, done = false;
    };
    QList<Row> m_rows;
    QHash<QString, int> m_toolRows; // tool_use_id -> row
    QString m_file, m_sessionId, m_cwd, m_title;
    QStringList m_touched;
    qint64 m_offset = 0;
    QByteArray m_partial;
    // True while load() reads the whole file, so rows are added with one
    // model reset instead of a signal per row.
    bool m_bulk = false;
    QFileSystemWatcher m_watcher;
    QTimer m_poll;
};
