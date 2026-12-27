#pragma once

#include <QObject>
#include <QSet>
#include <functional>
#include <QVariantList>

class QQuickTextDocument;
class QTextDocument;
#include <QColor>

// Hands work to the rest of the desktop: the editor, a terminal, the
// clipboard. Nothing here waits for the program it starts.
class Launcher : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString editor READ editor CONSTANT)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)

public:
    explicit Launcher(QObject *parent = nullptr);

    // The editor picked with `omarchy default editor`, else nvim.
    QString editor() const { return m_editor; }
    QString error() const { return m_error; }

    // Builds the command for opening `path` at `line`; public for tests.
    static QStringList editorCommand(const QString &editor, const QString &path, int line);

    // Opens the file in the editor, at `line` when it is above 0. Terminal
    // editors (nvim, vim, helix) open in a new terminal in the file's folder.
    Q_INVOKABLE bool openInEditor(const QString &path, int line = 0);
    Q_INVOKABLE bool openTerminal(const QString &directory);
    // Continues the chat in the real Claude Code CLI, in a terminal.
    Q_INVOKABLE bool resumeInTerminal(const QString &sessionId, const QString &directory, const QString &claude);
    Q_INVOKABLE void copy(const QString &text);
    // Brings the terminal window running process `pid` (a claude in a
    // terminal) to the front, on Hyprland. Returns false when no window
    // holds it, for example inside tmux.
    Q_INVOKABLE bool focusTerminal(qint64 pid);
    // The nearest of `pid` and its parents that is one of `windowPids`, or
    // 0; `parentOf` reads a process's parent. Public for tests.
    static qint64 windowOwner(qint64 pid, const QSet<qint64> &windowPids, const std::function<qint64(qint64)> &parentOf);

    // Images for the message box. A picture on the clipboard is saved as a
    // PNG under ~/.cache/vigil/images (so Claude can read it from a path,
    // like the CLI does with pasted images) and its path returned, or ""
    // when the clipboard holds no picture.
    Q_INVOKABLE QString pasteImage(const QString &directory = {});
    Q_INVOKABLE bool clipboardHasImage() const;
    // True for file names Claude can look at as pictures.
    Q_INVOKABLE bool isImage(const QString &path) const;

    // Selectable text (TextEdit) has no line-height setting, unlike Text,
    // and roomy lines matter for reading. Sets every block of the document
    // to `percent` line height; does nothing when already set, so it is
    // safe to call whenever the text changes.
    Q_INVOKABLE void spaceLines(QQuickTextDocument *document, int percent) const;
    // Links in rendered markdown take Qt's default dark blue, which is hard
    // to read on a dark background. Paints every link `color`, underlined
    // so colour is never the only sign.
    Q_INVOKABLE void colorLinks(QQuickTextDocument *document, const QColor &color) const;
    static void colorLinksIn(QTextDocument *doc, const QColor &color);

    // Your own Claude Code commands and skills, for the "/" menu: from
    // <folder>/.claude and ~/.claude, each {name: "/x", hint: "..."}.
    // The folder's own win over yours when names clash.
    Q_INVOKABLE QVariantList claudeCommands(const QString &folder) const;
    static QVariantList commandsIn(const QStringList &claudeDirs);

    // Every skill Claude can use here, for the Skills tab. Each is
    //   name, hint (its description), file (SKILL.md),
    //   source  "project" | "yours" | "anthropic" | "plugin"
    //   custom  true for skills you or this project wrote
    // Project skills first, then yours, Anthropic's, and plugins', each by name.
    Q_INVOKABLE QVariantList skills(const QString &folder) const;
    static QVariantList skillsIn(const QString &projectClaude, const QString &homeClaude);

    // How well `query` (what you typed after "/") matches a command or
    // skill: -1 for no match, else higher is better. The name counts most:
    // the same name, then a start ("rev" in "review"), a word start inside
    // it ("con" in "omarchy-contribute"), anywhere in it, then its letters
    // in order ("mkth" in "make-theme"). Three or more letters found only
    // in the description still count, a little. Case never matters.
    Q_INVOKABLE static int fuzzyScore(const QString &query, const QString &name, const QString &hint = {});

signals:
    void errorChanged();

private:
    bool start(const QStringList &command, const QString &directory);
    QString m_editor, m_error;
};
