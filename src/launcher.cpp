#include "launcher.h"

#include "activity.h"

#include <algorithm>
#include <QRegularExpression>

#include <QClipboard>
#include <QDateTime>
#include <QImage>
#include <QMimeData>
#include <QQuickTextDocument>
#include <QTextBlock>
#include <QTextBlockFormat>
#include <QTextCharFormat>
#include <QTextFragment>
#include <QTextCursor>
#include <QTextDocument>
#include <QDir>
#include <QDirIterator>
#include <QSet>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QFileInfo>
#include <QGuiApplication>
#include <QProcess>
#include <QStandardPaths>

namespace {
bool isTerminalEditor(const QString &editor) {
    static const QStringList terminal{"nvim", "vim", "vi", "hx", "helix", "nano", "micro"};
    return terminal.contains(QFileInfo(editor).fileName());
}
}

Launcher::Launcher(QObject *parent) : QObject(parent) {
    QFile file(QDir::homePath() + "/.local/state/omarchy/defaults/editor");
    if (file.open(QIODevice::ReadOnly))
        m_editor = QString::fromUtf8(file.readLine()).trimmed();
    if (m_editor == "sublime_text")
        m_editor = "subl";
    if (m_editor.isEmpty() || QStandardPaths::findExecutable(m_editor).isEmpty())
        m_editor = "nvim";
}

QStringList Launcher::editorCommand(const QString &editor, const QString &path, int line) {
    const QString name = QFileInfo(editor).fileName();
    if (isTerminalEditor(editor)) {
        QStringList command{"xdg-terminal-exec", "--app-id=org.omarchy." + name, "-e", editor};
        if (line > 0 && name != "hx" && name != "helix")
            command << QString("+%1").arg(line);
        command << (line > 0 && (name == "hx" || name == "helix") ? QString("%1:%2").arg(path).arg(line) : path);
        return command;
    }
    // GUI editors take path:line; VS Code and Cursor need -g to read it.
    if (line > 0 && (name == "code" || name == "cursor"))
        return {editor, "-g", QString("%1:%2").arg(path).arg(line)};
    if (line > 0 && (name == "zed" || name == "subl"))
        return {editor, QString("%1:%2").arg(path).arg(line)};
    return {editor, path};
}

bool Launcher::start(const QStringList &command, const QString &directory) {
    // uwsm-app puts the program in its own systemd scope, like Omarchy's own
    // launchers, so it outlives Vigil.
    if (command.isEmpty() || QStandardPaths::findExecutable(command.first()).isEmpty()) {
        m_error = tr("Could not find %1.").arg(command.value(0));
        emit errorChanged();
        return false;
    }
    QStringList full = command;
    QString program = full.takeFirst();
    if (!QStandardPaths::findExecutable("uwsm-app").isEmpty()) {
        full.prepend(program);
        full.prepend("--");
        program = "uwsm-app";
    }
    const bool ok = QProcess::startDetached(program, full, directory);
    m_error = ok ? QString() : tr("Could not start %1.").arg(command.first());
    emit errorChanged();
    return ok;
}

bool Launcher::openInEditor(const QString &path, int line) {
    const QStringList command = editorCommand(m_editor, path, line);
    return start(command, QFileInfo(path).absolutePath());
}

bool Launcher::openTerminal(const QString &directory) {
    return start({"xdg-terminal-exec", "--dir=" + directory}, directory);
}

bool Launcher::resumeInTerminal(const QString &sessionId, const QString &directory, const QString &claude) {
    QStringList command{"xdg-terminal-exec", "--dir=" + directory, "-e", claude.isEmpty() ? "claude" : claude};
    if (!sessionId.isEmpty())
        command << "--resume" << sessionId;
    return start(command, directory);
}

qint64 Launcher::windowOwner(qint64 pid, const QSet<qint64> &windowPids, const std::function<qint64(qint64)> &parentOf) {
    for (int depth = 0; pid > 1 && depth < 32; ++depth) {
        if (windowPids.contains(pid))
            return pid;
        pid = parentOf(pid);
    }
    return 0;
}

bool Launcher::focusTerminal(qint64 pid) {
    if (pid <= 0)
        return false;
    QProcess clients;
    clients.start("hyprctl", {"clients", "-j"});
    if (!clients.waitForFinished(2000))
        return false;
    QHash<qint64, QString> addressOf;
    QSet<qint64> pids;
    for (const QJsonValue &v : QJsonDocument::fromJson(clients.readAllStandardOutput()).array()) {
        const QJsonObject c = v.toObject();
        const qint64 p = c.value("pid").toInteger();
        pids.insert(p);
        addressOf.insert(p, c.value("address").toString());
    }
    const qint64 owner = windowOwner(pid, pids, Activity::parentPid);
    if (!owner)
        return false;
    const QString address = addressOf.value(owner);
    // Hyprland with a Lua config takes Lua expressions; older ones take
    // the classic dispatcher. Try the first, fall back to the second.
    QProcess lua;
    lua.start("hyprctl", {"dispatch", QString("hl.dsp.focus({ window = \"address:%1\" })").arg(address)});
    lua.waitForFinished(2000);
    // It answers "ok" when it focused the window. A window that just closed
    // gets "warning: … window not found" with exit code 0, so check the words.
    const QString out = QString::fromUtf8(lua.readAllStandardOutput() + lua.readAllStandardError()).trimmed();
    if (lua.exitCode() == 0 && out == "ok")
        return true;
    if (out.contains("not found", Qt::CaseInsensitive))
        return false;
    QProcess classic;
    classic.start("hyprctl", {"dispatch", "focuswindow", "address:" + address});
    classic.waitForFinished(2000);
    return classic.exitCode() == 0;
}

void Launcher::copy(const QString &text) {
    QGuiApplication::clipboard()->setText(text);
}

bool Launcher::clipboardHasImage() const {
    const QMimeData *mime = QGuiApplication::clipboard()->mimeData();
    return mime && mime->hasImage();
}

QString Launcher::pasteImage(const QString &directory) {
    const QImage image = QGuiApplication::clipboard()->image();
    if (image.isNull())
        return {};
    const QString dir = directory.isEmpty()
        ? QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + "/vigil/images"
        : directory;
    if (!QDir().mkpath(dir)) {
        m_error = tr("Could not save the picture.");
        emit errorChanged();
        return {};
    }
    // Seconds are not enough when pasting twice quickly, so add a counter.
    const QString stamp = QDateTime::currentDateTime().toString("yyyyMMdd-HHmmss");
    QString path;
    for (int i = 0; path.isEmpty() || QFileInfo::exists(path); ++i)
        path = QString("%1/paste-%2%3.png").arg(dir, stamp, i ? QString("-%1").arg(i) : QString());
    // Write beside the target, then rename, so a half-written file never
    // reaches Claude.
    const QString part = path + ".part";
    if (!image.save(part, "PNG") || !QFile::rename(part, path)) {
        QFile::remove(part);
        m_error = tr("Could not save the picture.");
        emit errorChanged();
        return {};
    }
    return path;
}

void Launcher::spaceLines(QQuickTextDocument *document, int percent) const {
    if (!document || !document->textDocument())
        return;
    QTextDocument *doc = document->textDocument();
    const QTextBlockFormat first = doc->firstBlock().blockFormat();
    if (first.lineHeightType() == QTextBlockFormat::ProportionalHeight && int(first.lineHeight()) == percent)
        return;
    QTextBlockFormat format;
    format.setLineHeight(percent, QTextBlockFormat::ProportionalHeight);
    QTextCursor cursor(doc);
    cursor.select(QTextCursor::Document);
    cursor.mergeBlockFormat(format);
}

void Launcher::colorLinksIn(QTextDocument *doc, const QColor &color) {
    if (!doc)
        return;
    QTextCharFormat format;
    format.setForeground(color);
    format.setFontUnderline(true);
    for (QTextBlock block = doc->begin(); block.isValid(); block = block.next()) {
        for (auto it = block.begin(); !it.atEnd(); ++it) {
            const QTextFragment fragment = it.fragment();
            const QTextCharFormat current = fragment.charFormat();
            if (!fragment.isValid() || !current.isAnchor() || current.foreground().color() == color)
                continue;
            QTextCursor cursor(doc);
            cursor.setPosition(fragment.position());
            cursor.setPosition(fragment.position() + fragment.length(), QTextCursor::KeepAnchor);
            cursor.mergeCharFormat(format);
        }
    }
}

void Launcher::colorLinks(QQuickTextDocument *document, const QColor &color) const {
    if (document)
        colorLinksIn(document->textDocument(), color);
}

bool Launcher::isImage(const QString &path) const {
    static const QStringList kinds{"png", "jpg", "jpeg", "gif", "webp"};
    return kinds.contains(QFileInfo(path).suffix().toLower());
}

// The description from a command's front matter, or its first line of text.
static QString describe(const QString &path) {
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return {};
    const QStringList lines = QString::fromUtf8(f.read(8192)).split('\n');
    bool front = !lines.isEmpty() && lines.first().trimmed() == "---";
    QString first;
    for (int i = front ? 1 : 0; i < lines.size(); ++i) {
        const QString l = lines[i].trimmed();
        if (front) {
            if (l == "---") {
                front = false;
                continue;
            }
            if (l.startsWith("description:")) {
                QString d = l.mid(12).trimmed();
                // A YAML block (">" or "|"): the text is on the indented
                // lines that follow, joined into one line.
                static const QRegularExpression block(QStringLiteral("^[>|][+-]?$"));
                if (block.match(d).hasMatch()) {
                    QStringList parts;
                    for (int j = i + 1; j < lines.size(); ++j) {
                        if (!lines[j].isEmpty() && !lines[j].at(0).isSpace())
                            break;
                        if (!lines[j].trimmed().isEmpty())
                            parts << lines[j].trimmed();
                    }
                    return parts.join(' ');
                }
                if (d.size() >= 2 && (d.startsWith('"') || d.startsWith('\'')) && d.endsWith(d[0]))
                    d = d.mid(1, d.size() - 2);
                return d;
            }
            continue;
        }
        if (first.isEmpty() && !l.isEmpty())
            first = l.startsWith('#') ? l.mid(l.indexOf(' ') + 1).trimmed() : l;
    }
    return first;
}

QVariantList Launcher::commandsIn(const QStringList &claudeDirs) {
    QVariantList out;
    QSet<QString> seen;
    auto add = [&](const QString &name, const QString &file) {
        if (name.isEmpty() || seen.contains(name))
            return;
        seen.insert(name);
        out.append(QVariantMap{{"name", "/" + name}, {"hint", describe(file)}});
    };
    for (const QString &dir : claudeDirs) {
        const QString commands = dir + "/commands";
        QDirIterator it(commands, {"*.md"}, QDir::Files, QDirIterator::Subdirectories);
        QStringList found;
        while (it.hasNext())
            found << it.next();
        found.sort();
        for (const QString &file : found) {
            QString rel = QDir(commands).relativeFilePath(file);
            rel.chop(3);
            add(rel.replace('/', ':'), file);
        }
        const QStringList skills = QDir(dir + "/skills").entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
        for (const QString &skill : skills) {
            const QString file = dir + "/skills/" + skill + "/SKILL.md";
            if (QFileInfo::exists(file))
                add(skill, file);
        }
    }
    return out;
}

QVariantList Launcher::claudeCommands(const QString &folder) const {
    QStringList dirs;
    if (!folder.isEmpty())
        dirs << QDir(folder).filePath(".claude");
    dirs << QDir::homePath() + "/.claude";
    return commandsIn(dirs);
}

QVariantList Launcher::skillsIn(const QString &projectClaude, const QString &homeClaude) {
    QVariantList out;
    QSet<QString> seen;
    auto addDir = [&](const QString &dir, const QString &source, const QString &prefix) {
        const QStringList names = QDir(dir).entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
        for (const QString &skill : names) {
            const QString file = dir + "/" + skill + "/SKILL.md";
            const QString name = prefix + skill;
            if (!QFileInfo::exists(file) || seen.contains(name))
                continue;
            seen.insert(name);
            out << QVariantMap{{"name", name}, {"hint", describe(file)}, {"file", file},
                               {"source", source}, {"custom", source == "project" || source == "yours"}};
        }
    };
    if (!projectClaude.isEmpty())
        addDir(projectClaude + "/skills", "project", {});
    addDir(homeClaude + "/skills", "yours", {});
    // Skills synced from your Claude account live one folder deeper.
    const QString synced = homeClaude + "/skills/synced";
    for (const QString &bucket : QDir(synced).entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name))
        addDir(synced + "/" + bucket, "anthropic", {});
    // Installed plugins (not everything in a marketplace).
    QFile f(homeClaude + "/plugins/installed_plugins.json");
    if (f.open(QIODevice::ReadOnly)) {
        const QJsonObject plugins = QJsonDocument::fromJson(f.readAll()).object().value("plugins").toObject();
        for (auto it = plugins.begin(); it != plugins.end(); ++it) {
            const QString plugin = it.key().section('@', 0, 0);
            const QJsonArray installs = it.value().toArray();
            if (!installs.isEmpty())
                addDir(installs.last().toObject().value("installPath").toString() + "/skills", "plugin", plugin + ":");
        }
    }
    return out;
}

QVariantList Launcher::skills(const QString &folder) const {
    return skillsIn(folder.isEmpty() ? QString() : QDir(folder).filePath(".claude"), QDir::homePath() + "/.claude");
}

int Launcher::fuzzyScore(const QString &query, const QString &name, const QString &hint) {
    auto bare = [](QString t) {
        t = t.trimmed().toLower();
        return t.startsWith('/') ? t.mid(1) : t;
    };
    const QString q = bare(query), n = bare(name);
    if (q.isEmpty())
        return 1;
    if (n == q)
        return 1000;
    if (n.startsWith(q))
        return 900 - std::min<int>(100, n.size() - q.size());
    auto isBreak = [](QChar c) { return c == '-' || c == '_' || c == ':' || c == ' ' || c == '.' || c == '/'; };
    for (int i = 1; i < n.size(); ++i)
        if (isBreak(n[i - 1]) && n.mid(i).startsWith(q))
            return 700 - std::min<int>(100, i);
    if (const int at = n.indexOf(q); at >= 0)
        return 550 - std::min<int>(100, at);
    // Its letters in order: fewer gaps and more word starts score higher.
    int pos = 0, gaps = 0, starts = 0, last = -1;
    for (const QChar c : q) {
        while (pos < n.size() && n[pos] != c)
            ++pos;
        if (pos >= n.size()) {
            last = -2;
            break;
        }
        if (last >= 0 && pos != last + 1)
            ++gaps;
        if (pos == 0 || isBreak(n[pos - 1]))
            ++starts;
        last = pos++;
    }
    if (last != -2)
        return std::max(150, 400 - 25 * gaps + 20 * starts);
    if (q.size() >= 3 && hint.toLower().contains(q))
        return 100;
    return -1;
}
