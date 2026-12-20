#pragma once

#include <QAbstractListModel>
#include <QDateTime>
#include <QFileSystemWatcher>
#include <QHash>
#include <QSet>
#include <QTimer>

// One Claude Code chat, read from its .jsonl and followed live as lines are
// appended. Each row is one thing to show in the chat pane. Tool results are
// folded into the row of the tool call they answer (matched by tool_use_id).
// Sub-agent lines (isSidechain) and bookkeeping lines are skipped.
class Transcript : public QAbstractListModel {
    Q_OBJECT
    Q_PROPERTY(QString file READ file NOTIFY loaded)
    Q_PROPERTY(QString sessionId READ sessionId NOTIFY loaded)
    // True when the loaded log is a helper agent's (in <session>/subagents/).
    // Its first "user" line is the task the main chat gave it, and it can't
    // take messages: the CLI can't resume a helper agent.
    Q_PROPERTY(bool isAgent READ isAgent NOTIFY loaded)
    // For a helper agent: the main chat's log, so the UI can go back to it.
    Q_PROPERTY(QString parentFile READ parentFile NOTIFY loaded)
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
    //   added, removed  int, lines over all its calls that worked
    Q_PROPERTY(QVariantList fileSummary READ fileSummary NOTIFY workChanged)
    // Claude's newest to-do list (from the latest TodoWrite call), in order:
    //   content, activeForm (present-tense text), status
    //   ("pending" | "in_progress" | "completed")
    Q_PROPERTY(QVariantList todos READ todos NOTIFY workChanged)
    // Skills and slash commands used in this chat, first use first:
    //   name     skill or command name, without a leading "/"
    //   count    how many times
    //   row      model row of the newest use
    //   byYou    true when you typed it as /name, false when Claude chose it
    Q_PROPERTY(QVariantList skillsUsed READ skillsUsed NOTIFY workChanged)
    // Absolute path of the file whose edit is in flight right now, or "".
    Q_PROPERTY(QString activeFile READ activeFile NOTIFY workChanged)

    // The graph: what Claude touched, as nodes and links, for the
    // Obsidian-style view. Built from Read/Edit/MultiEdit/Write/NotebookEdit
    // calls; sub-agent lines stay skipped. Updated with workChanged.
    // Nodes, in first-seen order:
    //   id        "turn:<n>" or "file:<absolute path>"
    //   kind      "turn" | "file"
    //   label     turn: the prompt's first line, at most 60 chars;
    //             file: the file name
    //   turn      int, 1-based turn number (turn nodes), else 0
    //   path      absolute path (file nodes), else ""
    //   dir       like fileSummary's dir (file nodes), else ""
    //   group     first segment of dir ("src"), "" at the top or for turns;
    //             the view colours nodes by it
    //   reads     int, Read calls on this file
    //   edits     int, Edit/MultiEdit/Write/NotebookEdit calls on this file
    //   created   bool, the first change to this file was a Write
    //   weight    int, number of links touching the node (for its size)
    //   row       int, model row of the node's newest action (turn: the
    //             user message row) for "Show in chat"
    //   active    bool, a call on this file is in flight
    //   timeMs    qint64, newest action time
    // A turn is each real user prompt (not tool results, not notices).
    // Links, one per (turn, file, action):
    //   from      turn node id
    //   to        file node id
    //   action    "read" | "edit" | "create"
    //   count     int, how many such calls in that turn
    Q_PROPERTY(QVariantList graphNodes READ graphNodes NOTIFY workChanged)
    Q_PROPERTY(QVariantList graphLinks READ graphLinks NOTIFY workChanged)

    // Token usage from the assistant lines' message.usage:
    //   contextTokens  int, newest assistant line's input_tokens +
    //                  cache_read_input_tokens + cache_creation_input_tokens
    //                  (how full the context window is right now)
    //   contextLimit   int, 1000000 when the model id contains "[1m]",
    //                  else 200000
    //   outputTokens   int, sum of output_tokens over the chat
    //   inputTokens    int, sum of the three input fields over the chat
    //   model          newest message.model ("claude-opus-5-5"), or ""
    //   turns          int, number of turns
    // Lines repeated with the same message.id are counted once.
    Q_PROPERTY(QVariantMap usage READ usage NOTIFY usageChanged)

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
        ReasonRole,
        // Local pictures in this row, absolute paths, checked to be safe to
        // show (Images::usable): a Read of a picture, pictures you pasted,
        // and picture paths named in Claude's words or a command's output.
        ImagesRole
    };
    Q_ENUM(Role)

    explicit Transcript(QObject *parent = nullptr);

    QString file() const { return m_file; }
    QString sessionId() const { return m_sessionId; }
    bool isAgent() const { return m_isAgent; }
    QString parentFile() const;
    QString cwd() const { return m_cwd; }
    QString title() const { return m_title; }
    QStringList touchedFiles() const { return m_touched; }
    QVariantList fileSummary() const;
    QVariantList todos() const { return m_todos; }
    QVariantList skillsUsed() const;
    QString activeFile() const;
    QVariantList graphNodes() const;
    QVariantList graphLinks() const;
    QVariantMap usage() const;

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
    // "What changed" (Activity::summarize) for the turn that `row` ends.
    // Empty unless `row` is Claude's last text in its turn and the turn
    // used a tool. While the newest turn still runs its last text may not
    // be final, so pass newestDone false then and it stays empty.
    Q_INVOKABLE QVariantMap turnChanges(int row, bool newestDone = true) const;
    // The chat's steps for replaying it on the map, in order: each prompt
    // and each tool call (to-do updates left out):
    //   row, kind ("prompt" | "read" | "edit" | "run" | "other"), words
    //   (plain: "Editing app.ts"; a prompt's text), path (file, or ""),
    //   images, timeMs, added, removed, isError, done
    Q_INVOKABLE QVariantList replaySteps() const;
    // Every picture in the chat, in order, each once (for the viewer).
    Q_INVOKABLE QStringList allImages() const;
    // Where pasted pictures are saved (tests point it elsewhere).
    void setImageCache(const QString &dir) { m_imageCache = dir; }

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
    void usageChanged();

private:
    void readMore();

    struct Row {
        QString kind, text, tool, summary, filePath, oldText, newText, result, uuid, toolUseId, reason, command;
        QDateTime time;
        bool isError = false, done = false;
        int added = 0, removed = 0; // file tools: lines, from the full input
        QStringList images;
    };
    QList<Row> m_rows;
    QHash<QString, int> m_toolRows; // tool_use_id -> row
    QString m_file, m_sessionId, m_cwd, m_title;
    QStringList m_touched;
    QVariantList m_todos;
    QStringList m_skillOrder;
    QHash<QString, QVariantMap> m_skills;
    void noteSkill(const QString &name, bool byYou);
    QString m_lastReason; // newest assistant text in the current turn
    // Turn bookkeeping for the graph: each row's turn number (0 before the
    // first prompt), and each turn's prompt row.
    QList<int> m_rowTurn;
    QList<int> m_turnRows;
    QVariantMap m_usage;
    QSet<QString> m_usageSeen; // message ids already counted
    qint64 m_offset = 0;
    QByteArray m_partial;
    // True while load() reads the whole file, so rows are added with one
    // model reset instead of a signal per row.
    bool m_bulk = false;
    bool m_isAgent = false;
    QString m_imageCache;
    QFileSystemWatcher m_watcher;
    QTimer m_poll;
};
