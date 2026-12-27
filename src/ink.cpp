#include "ink.h"

#include <QRegularExpression>
#include <QSet>

namespace {

QString family(QString lang) {
    lang = lang.trimmed().toLower();
    static const QSet<QString> sh{"sh", "bash", "zsh", "shell", "console", "shellsession", "fish"};
    static const QSet<QString> js{"js", "javascript", "jsx", "ts", "typescript", "tsx", "mjs", "cjs"};
    static const QSet<QString> py{"py", "python", "python3"};
    static const QSet<QString> c{"c", "h", "cpp", "c++", "cc", "hpp", "cxx", "hh"};
    if (sh.contains(lang))
        return "sh";
    if (js.contains(lang))
        return "js";
    if (py.contains(lang))
        return "py";
    if (c.contains(lang))
        return "c";
    if (lang == "qml")
        return "qml";
    if (lang == "json" || lang == "jsonc" || lang == "json5")
        return "json";
    if (lang == "md" || lang == "markdown")
        return "md";
    return {};
}

const QSet<QString> &keywords(const QString &fam) {
    static const QSet<QString> sh{"if", "then", "else", "elif", "fi", "for", "in", "do", "done", "while", "until",
                                  "case", "esac", "function", "return", "local", "export", "exit", "set", "unset"};
    static const QSet<QString> js{"break", "case", "catch", "class", "const", "continue", "debugger", "default",
                                  "delete", "do", "else", "export", "extends", "finally", "for", "function", "if",
                                  "import", "in", "instanceof", "let", "new", "return", "super", "switch", "this",
                                  "throw", "try", "typeof", "var", "void", "while", "with", "yield", "async",
                                  "await", "of", "from", "as", "interface", "type", "enum", "implements", "true",
                                  "false", "null", "undefined"};
    static const QSet<QString> qml = [] {
        QSet<QString> k = js;
        k += QSet<QString>{"property", "signal", "readonly", "required", "alias", "component", "pragma", "on"};
        return k;
    }();
    static const QSet<QString> py{"and", "as", "assert", "async", "await", "break", "class", "continue", "def",
                                  "del", "elif", "else", "except", "False", "finally", "for", "from", "global",
                                  "if", "import", "in", "is", "lambda", "None", "nonlocal", "not", "or", "pass",
                                  "raise", "return", "True", "try", "while", "with", "yield", "self"};
    static const QSet<QString> c{"auto", "break", "case", "char", "const", "continue", "default", "do", "double",
                                 "else", "enum", "extern", "float", "for", "goto", "if", "inline", "int", "long",
                                 "return", "short", "signed", "sizeof", "static", "struct", "switch", "typedef",
                                 "union", "unsigned", "void", "volatile", "while", "bool", "true", "false",
                                 "nullptr", "class", "public", "private", "protected", "virtual", "override",
                                 "template", "typename", "namespace", "using", "new", "delete", "this",
                                 "constexpr", "const_cast", "static_cast", "explicit", "noexcept", "final"};
    static const QSet<QString> json{"true", "false", "null"};
    static const QSet<QString> none;
    if (fam == "sh")
        return sh;
    if (fam == "js")
        return js;
    if (fam == "qml")
        return qml;
    if (fam == "py")
        return py;
    if (fam == "c")
        return c;
    if (fam == "json")
        return json;
    return none;
}

bool identStart(QChar ch, const QString &fam) {
    return ch.isLetter() || ch == '_' || (ch == '$' && (fam == "js" || fam == "qml"));
}
bool identChar(QChar ch) { return ch.isLetterOrNumber() || ch == '_' || ch == '$'; }

void push(QList<Ink::Token> &out, const QString &role, const QString &text) {
    if (text.isEmpty())
        return;
    if (!out.isEmpty() && out.last().role == role)
        out.last().text += text;
    else
        out.append({role, text});
}

// Markdown, a line at a time: headings as keywords, quotes as comments,
// `code` and fenced lines as strings.
QList<Ink::Token> markdown(const QString &code) {
    QList<Ink::Token> out;
    bool fence = false;
    const QStringList lines = code.split('\n');
    for (int li = 0; li < lines.size(); ++li) {
        const QString &line = lines[li];
        const QString nl = li + 1 < lines.size() ? QStringLiteral("\n") : QString();
        const QString t = line.trimmed();
        if (t.startsWith("```") || t.startsWith("~~~")) {
            fence = !fence;
            push(out, "string", line + nl);
            continue;
        }
        if (fence) {
            push(out, "string", line + nl);
            continue;
        }
        if (t.startsWith('#')) {
            push(out, "keyword", line + nl);
            continue;
        }
        if (t.startsWith('>')) {
            push(out, "comment", line + nl);
            continue;
        }
        int i = 0;
        while (i < line.size()) {
            if (line[i] == '`') {
                const int end = line.indexOf('`', i + 1);
                if (end > i) {
                    push(out, "string", line.mid(i, end - i + 1));
                    i = end + 1;
                    continue;
                }
            }
            push(out, "", QString(line[i]));
            ++i;
        }
        push(out, "", nl);
    }
    return out;
}

QString escape(const QString &s) { return s.toHtmlEscaped(); }

QString html(const QList<Ink::Token> &tokens, const QVariantMap &colors) {
    QString out = QStringLiteral("<div style=\"white-space: pre-wrap;\">");
    for (const Ink::Token &t : tokens) {
        // Lines break with <br>, so the TextEdit keeps them however it reads
        // the white space.
        const QString body = escape(t.text).replace('\n', QStringLiteral("<br>"));
        const QString color = colors.value(t.role).toString();
        if (t.role.isEmpty() || color.isEmpty()) {
            out += body;
            continue;
        }
        out += QStringLiteral("<span style=\"color:%1;%2\">%3</span>")
                   .arg(color, t.role == "comment" ? QStringLiteral("font-style:italic;") : QString(), body);
    }
    return out + QStringLiteral("</div>");
}

} // namespace

QString Ink::kindOf(const QString &tool) {
    static const QSet<QString> run{"Bash", "BashOutput", "KillShell", "KillBash", "PowerShell", "Monitor"};
    static const QSet<QString> edit{"Edit", "MultiEdit", "Write", "NotebookEdit"};
    static const QSet<QString> read{"Read", "Grep", "Glob", "LS", "NotebookRead", "ToolSearch"};
    static const QSet<QString> web{"WebFetch", "WebSearch"};
    if (run.contains(tool))
        return "run";
    if (edit.contains(tool))
        return "edit";
    if (read.contains(tool))
        return "read";
    if (web.contains(tool))
        return "web";
    if (tool == "Skill")
        return "skill";
    if (tool == "Agent" || tool == "Task" || tool == "SendMessage" || tool.startsWith("Task"))
        return "agent";
    return "other";
}

QString Ink::wordFor(const QString &tool) {
    if (tool == "Bash" || tool == "PowerShell")
        return tr("Run");
    if (tool == "BashOutput" || tool == "Monitor")
        return tr("Output");
    if (tool == "KillShell" || tool == "KillBash")
        return tr("Stop");
    if (tool == "Edit" || tool == "MultiEdit" || tool == "NotebookEdit")
        return tr("Edit");
    if (tool == "Write")
        return tr("Write");
    if (tool == "Read" || tool == "NotebookRead")
        return tr("Read");
    if (tool == "Grep" || tool == "Glob" || tool == "LS" || tool == "ToolSearch")
        return tr("Search");
    if (tool == "Agent" || tool == "Task")
        return tr("Agent");
    if (tool == "SendMessage")
        return tr("Message");
    if (tool.startsWith("Task"))
        return tr("Task");
    if (tool == "WebFetch")
        return tr("Web");
    if (tool == "WebSearch")
        return tr("Web search");
    if (tool == "Skill")
        return tr("Skill");
    if (tool == "TodoWrite")
        return tr("To-do");
    // An MCP tool: mcp__server__tool says it best as its last part.
    if (tool.startsWith("mcp__"))
        return tool.section("__", -1);
    return tool;
}

QString Ink::glyphFor(const QString &kind) {
    if (kind == "run")
        return "$";
    if (kind == "edit")
        return QStringLiteral("✎");
    if (kind == "read")
        return QStringLiteral("⌕");
    if (kind == "agent")
        return QStringLiteral("⇄");
    if (kind == "web")
        return QStringLiteral("⊕");
    if (kind == "skill")
        return QStringLiteral("✦");
    return QStringLiteral("·");
}

QVariantList Ink::splitIds(const QString &text) {
    static const QRegularExpression id(
        QStringLiteral("\\b(?:[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}"
                       "|(?:toolu|msg|req|agent|task|session|call)_[A-Za-z0-9]{6,}"
                       "|(?=[0-9a-f]*[0-9])(?=[0-9a-f]*[a-f])[0-9a-f]{7,40})\\b"));
    QVariantList out;
    qsizetype at = 0;
    auto it = id.globalMatch(text);
    while (it.hasNext()) {
        const auto m = it.next();
        if (m.capturedStart() > at)
            out << QVariantMap{{"text", text.mid(at, m.capturedStart() - at)}, {"id", false}};
        out << QVariantMap{{"text", m.captured()}, {"id", true}};
        at = m.capturedEnd();
    }
    if (at < text.size())
        out << QVariantMap{{"text", text.mid(at)}, {"id", false}};
    return out;
}

bool Ink::knows(const QString &lang) { return !family(lang).isEmpty(); }

QList<Ink::Token> Ink::tokens(const QString &code, const QString &lang) {
    const QString fam = family(lang);
    if (fam.isEmpty()) {
        QList<Token> plain;
        push(plain, QString(), code);
        return plain;
    }
    if (fam == "md")
        return markdown(code);

    const QSet<QString> &keys = keywords(fam);
    const bool slashComments = fam == "js" || fam == "qml" || fam == "c" || fam == "json";
    const bool hashComments = fam == "sh" || fam == "py";
    QList<Token> out;
    const qsizetype n = code.size();
    qsizetype i = 0;
    auto atLineStart = [&](qsizetype p) {
        for (qsizetype k = p - 1; k >= 0 && code[k] != '\n'; --k)
            if (!code[k].isSpace())
                return false;
        return true;
    };
    while (i < n) {
        const QChar ch = code[i];
        const QChar next = i + 1 < n ? code[i + 1] : QChar();
        // Comments.
        if ((slashComments && ch == '/' && next == '/')
            || (hashComments && ch == '#' && (fam == "py" || i == 0 || code[i - 1].isSpace()))) {
            const qsizetype end = code.indexOf('\n', i);
            const qsizetype stop = end < 0 ? n : end;
            push(out, "comment", code.mid(i, stop - i));
            i = stop;
            continue;
        }
        if (slashComments && ch == '/' && next == '*') {
            const qsizetype end = code.indexOf("*/", i + 2);
            const qsizetype stop = end < 0 ? n : end + 2;
            push(out, "comment", code.mid(i, stop - i));
            i = stop;
            continue;
        }
        // A C preprocessor line's directive: #include, #define.
        if (fam == "c" && ch == '#' && atLineStart(i)) {
            qsizetype j = i + 1;
            while (j < n && code[j].isLetter())
                ++j;
            push(out, "keyword", code.mid(i, j - i));
            i = j;
            continue;
        }
        // Strings.
        if (ch == '"' || ch == '\'' || (ch == '`' && (fam == "js" || fam == "qml"))) {
            const bool triple = fam == "py" && code.mid(i, 3) == QString(3, ch);
            const bool raw = fam == "sh" && ch == '\'';
            const bool multiline = triple || ch == '`';
            qsizetype j = i + (triple ? 3 : 1);
            while (j < n) {
                if (code[j] == '\\' && !raw) {
                    j += 2;
                    continue;
                }
                if (triple ? code.mid(j, 3) == QString(3, ch) : code[j] == ch) {
                    j += triple ? 3 : 1;
                    break;
                }
                if (code[j] == '\n' && !multiline && fam != "sh")
                    break;
                ++j;
            }
            j = std::min(j, n);
            push(out, "string", code.mid(i, j - i));
            i = j;
            continue;
        }
        // Numbers: a digit not inside a word.
        if (ch.isDigit() && (i == 0 || !identChar(code[i - 1]))) {
            qsizetype j = i + 1;
            while (j < n && (code[j].isLetterOrNumber() || code[j] == '.' || code[j] == '_'))
                ++j;
            push(out, "number", code.mid(i, j - i));
            i = j;
            continue;
        }
        // Words: keywords, or plain.
        if (identStart(ch, fam)) {
            qsizetype j = i + 1;
            while (j < n && identChar(code[j]))
                ++j;
            const QString word = code.mid(i, j - i);
            push(out, keys.contains(word) ? QStringLiteral("keyword") : QString(), word);
            i = j;
            continue;
        }
        push(out, QString(), QString(ch));
        ++i;
    }
    return out;
}

QString Ink::highlight(const QString &code, const QString &lang, const QVariantMap &colors) {
    return html(tokens(code, lang), colors);
}

QList<Ink::Token> Ink::commandTokens(const QString &cmd) {
    QList<Token> out;
    const qsizetype n = cmd.size();
    qsizetype i = 0;
    bool expectName = true;  // the next word names a program
    static const QSet<QString> prefixes{"sudo", "env", "time", "nice", "exec", "command", "xargs"};
    static const QString ops = QStringLiteral("|&;()<>");
    while (i < n) {
        const QChar ch = cmd[i];
        if (ch.isSpace()) {
            qsizetype j = i;
            while (j < n && cmd[j].isSpace())
                ++j;
            push(out, QString(), cmd.mid(i, j - i));
            i = j;
            continue;
        }
        // Operators start a new command: | || && ; ( ) and redirections.
        if (ch == '|' || ch == '&' || ch == ';' || ch == '(' || ch == ')' || ch == '<' || ch == '>') {
            qsizetype j = i;
            while (j < n && ops.contains(cmd[j]))
                ++j;
            const QString op = cmd.mid(i, j - i);
            push(out, QString(), op);
            if (!op.contains('>') && !op.contains('<'))
                expectName = true;
            i = j;
            continue;
        }
        // One word, quotes and all.
        qsizetype j = i;
        bool quoted = false;
        while (j < n && !cmd[j].isSpace() && !ops.contains(cmd[j])) {
            if (cmd[j] == '"' || cmd[j] == '\'') {
                const QChar q = cmd[j];
                quoted = true;
                ++j;
                while (j < n && cmd[j] != q) {
                    if (cmd[j] == '\\' && q == '"')
                        ++j;
                    ++j;
                }
            }
            ++j;
        }
        j = std::min(j, n);
        const QString word = cmd.mid(i, j - i);
        QString role;
        static const QRegularExpression assignment(QStringLiteral("^[A-Za-z_][A-Za-z0-9_]*="));
        if (expectName && assignment.match(word).hasMatch()) {
            role = QString();  // FOO=bar before the program
        } else if (expectName) {
            role = QStringLiteral("name");
            if (!prefixes.contains(word))
                expectName = false;
        } else if (word.startsWith('-')) {
            role = QStringLiteral("flag");
        } else if (quoted || word.contains('/') || word.startsWith('~') || word.startsWith('.')) {
            role = QStringLiteral("string");
        }
        push(out, role, word);
        i = j;
    }
    return out;
}

QString Ink::command(const QString &cmd, const QVariantMap &colors) {
    // <font> rather than CSS, so a one-line Text in StyledText can show it
    // and still elide.
    QString out;
    for (const Token &t : commandTokens(cmd)) {
        const QString body = escape(t.text).replace('\n', QStringLiteral("<br>"));
        const QString color = colors.value(t.role).toString();
        out += t.role.isEmpty() || color.isEmpty() ? body : QStringLiteral("<font color=\"%1\">%2</font>").arg(color, body);
    }
    return out;
}
