#include "chatlist.h"

#include "ink.h"

#include <QDateTime>
#include <QStringList>
#include <algorithm>

namespace {

struct Chat {
    QVariantMap map;
    QString view;
    int rank = 2;
    qint64 updated = 0;
};

struct Group {
    QString key, name;
    QList<Chat> chats;
    int rank = 2;
    qint64 newest = 0;
};

QSet<QString> setOf(const QVariant &v) {
    QSet<QString> out;
    for (const QVariant &item : v.toList())
        out.insert(item.toString());
    return out;
}

bool agentsShown(const QVariantMap &s, const QVariantList &agents, const ChatList::Options &o) {
    if (agents.isEmpty())
        return false;
    const QString id = s.value("id").toString();
    const auto toggle = o.agentToggles.constFind(id);
    if (toggle != o.agentToggles.cend())
        return toggle.value();
    if (!o.current.isEmpty() && s.value("file").toString() == o.current)
        return true;
    for (const QVariant &v : agents) {
        const QVariantMap a = v.toMap();
        if (a.value("live").toBool() || (!o.current.isEmpty() && a.value("file").toString() == o.current))
            return true;
    }
    return false;
}

// Every key every row carries, with a neutral value, so a ListModel sees
// the same roles on every row.
QVariantMap blankRow(const Group &g) {
    return {{"kind", QString()},        {"id", QString()},       {"group", g.key},
            {"project", g.name},        {"monogram", ChatList::monogram(g.name)},
            {"hue", ChatList::hue(g.key)},
            {"file", QString()},        {"cwd", QString()},      {"title", QString()},
            {"view", QStringLiteral("idle")}, {"doing", QString()}, {"updatedMs", 0.0},
            {"live", false},            {"depth", 0},            {"chatId", QString()},
            {"agentCount", 0},          {"agentsLive", 0},       {"finished", true},
            {"agentModel", QString()},  {"needCount", 0},        {"workCount", 0},
            {"chatCount", 0},           {"collapsed", false},    {"earlierCount", 0},
            {"earlierOpen", false},     {"folded", false},       {"steps", 0},
            {"stepKey", QString()},     {"stepWords", QString()}, {"stepKinds", QString()}};
}

void addChat(QVariantList &out, const Group &g, const Chat &c, bool folded, const ChatList::Options &o) {
    const QVariantMap &s = c.map;
    const QVariantList agents = s.value("agents").toList();
    int agentsLive = 0;
    for (const QVariant &a : agents)
        agentsLive += a.toMap().value("live").toBool();

    QVariantMap row = blankRow(g);
    const QString id = s.value("id").toString();
    row["kind"] = QStringLiteral("chat");
    row["id"] = id;
    row["file"] = s.value("file");
    row["cwd"] = s.value("cwd");
    row["title"] = s.value("title");
    row["view"] = c.view;
    row["doing"] = s.value("doing").toString();
    row["updatedMs"] = double(c.updated);
    row["live"] = s.value("live").toBool();
    row["chatId"] = id;
    row["agentCount"] = int(agents.size());
    row["agentsLive"] = agentsLive;
    row["folded"] = folded;
    if (c.view == "working") {
        // The last few steps, for the row's strip of dots.
        QStringList recent = s.value("recent").toStringList();
        if (recent.size() > 5)
            recent = recent.mid(recent.size() - 5);
        QStringList words;
        for (const QString &r : recent) {
            const int tab = r.indexOf('\t');
            words << (tab >= 0 ? r.mid(tab + 1) : r);
        }
        row["steps"] = int(recent.size());
        if (!recent.isEmpty())
            row["stepKey"] = recent.last().section('\t', 0, 0);
        row["stepWords"] = words.join('\n');
        // Each step's kind, for its dot's colour, in the same order.
        QStringList tools = s.value("recentTools").toStringList();
        if (tools.size() > 5)
            tools = tools.mid(tools.size() - 5);
        QStringList kinds;
        for (const QString &t : std::as_const(tools))
            kinds << Ink::kindOf(t);
        if (kinds.size() == recent.size())
            row["stepKinds"] = kinds.join(',');
    }
    out << row;

    if (!agentsShown(s, agents, o))
        return;
    for (const QVariant &v : agents) {
        const QVariantMap a = v.toMap();
        QVariantMap ar = blankRow(g);
        const bool live = a.value("live").toBool(), finished = a.value("finished").toBool();
        ar["kind"] = QStringLiteral("agent");
        ar["id"] = QStringLiteral("agent:") + a.value("id").toString();
        ar["file"] = a.value("file");
        ar["cwd"] = s.value("cwd");
        ar["title"] = a.value("title");
        ar["view"] = live ? QStringLiteral("working") : finished ? QStringLiteral("done") : QStringLiteral("idle");
        ar["updatedMs"] = a.value("updatedMs").toDouble();
        ar["live"] = live;
        ar["depth"] = 1;
        ar["chatId"] = id;
        ar["finished"] = finished;
        ar["agentModel"] = a.value("model");
        ar["folded"] = folded;
        out << ar;
    }
}

} // namespace

QString ChatList::view(const QVariantMap &s, const QSet<QString> &running, const QSet<QString> &asking) {
    const QString id = s.value("id").toString();
    if (running.contains(id))
        return QStringLiteral("working");
    if (s.value("state").toString() == "waiting" || asking.contains(id))
        return QStringLiteral("waiting");
    if (s.value("unread").toBool())
        return QStringLiteral("yourturn");
    const QString state = s.value("state").toString();
    return state.isEmpty() ? QStringLiteral("idle") : state;
}

int ChatList::rank(const QString &view) {
    if (view == "waiting" || view == "yourturn")
        return 0;
    return view == "working" ? 1 : 2;
}

QString ChatList::monogram(const QString &project) {
    // Words split at anything that isn't a letter or digit, and where a
    // lower-case letter meets a capital ("myBlog").
    QStringList words;
    QString word;
    for (const QChar ch : project) {
        if (!ch.isLetterOrNumber()) {
            if (!word.isEmpty())
                words << word;
            word.clear();
            continue;
        }
        if (ch.isUpper() && !word.isEmpty() && word.back().isLower()) {
            words << word;
            word.clear();
        }
        word += ch;
    }
    if (!word.isEmpty())
        words << word;
    if (words.isEmpty())
        return QStringLiteral("?");
    QString out = words[0].left(1).toUpper();
    if (words.size() > 1)
        out += words[1].left(1).toUpper();
    return out;
}

int ChatList::hue(const QString &key) {
    // FNV-1a over the UTF-8 bytes: qHash is seeded per process, and the
    // colour must not change between runs.
    quint32 h = 2166136261u;
    for (const char byte : key.toUtf8()) {
        h ^= quint8(byte);
        h *= 16777619u;
    }
    return int(h & 0x7fffffff);
}

QString ChatList::groupKey(const QString &cwd, const QString &project) {
    return cwd.isEmpty() ? project : cwd;
}

QVariantList ChatList::layout(const QVariantList &sessions, const Options &o) {
    const QStringList words = o.query.trimmed().toLower().split(' ', Qt::SkipEmptyParts);
    const bool searching = !words.isEmpty();

    QList<Group> groups;
    QHash<QString, int> byKey;
    for (const QVariant &v : sessions) {
        const QVariantMap s = v.toMap();
        const QString project = s.value("project").toString().isEmpty() ? tr("Other") : s.value("project").toString();
        if (searching) {
            const QString hay = (s.value("title").toString() + ' ' + project).toLower();
            if (std::any_of(words.cbegin(), words.cend(), [&](const QString &w) { return !hay.contains(w); }))
                continue;
        }
        const QString key = groupKey(s.value("cwd").toString(), project);
        auto found = byKey.constFind(key);
        if (found == byKey.cend()) {
            found = byKey.insert(key, int(groups.size()));
            groups.append(Group{key, project, {}, 2, 0});
        }
        Chat c;
        c.map = s;
        c.view = view(s, o.running, o.asking);
        c.rank = rank(c.view);
        c.updated = s.value("updatedMs").toLongLong();
        Group &g = groups[found.value()];
        g.rank = std::min(g.rank, c.rank);
        g.newest = std::max(g.newest, c.updated);
        g.chats.append(c);
    }

    // Projects with a chat that needs you first, then working ones, then
    // the rest, newest first; the name breaks ties so the order is steady.
    std::stable_sort(groups.begin(), groups.end(), [](const Group &a, const Group &b) {
        if (a.rank != b.rank)
            return a.rank < b.rank;
        if (a.newest != b.newest)
            return a.newest > b.newest;
        return a.name.compare(b.name, Qt::CaseInsensitive) < 0;
    });

    QVariantList out;
    for (Group &g : groups) {
        std::stable_sort(g.chats.begin(), g.chats.end(), [](const Chat &a, const Chat &b) {
            if (a.rank != b.rank)
                return a.rank < b.rank;
            return a.updated > b.updated;
        });
        int need = 0, work = 0;
        for (const Chat &c : std::as_const(g.chats)) {
            need += c.rank == 0;
            work += c.rank == 1;
        }
        // Chats older than two days that need nothing fold into "Earlier".
        // The open chat never folds, and a search shows every match.
        QList<Chat> shown, earlier;
        for (const Chat &c : std::as_const(g.chats)) {
            const bool isCurrent = !o.current.isEmpty() && c.map.value("file").toString() == o.current;
            const bool old = o.now - c.updated > o.foldAfterMs;
            if (!searching && old && c.rank == 2 && !isCurrent)
                earlier << c;
            else
                shown << c;
        }
        const bool collapsed = !searching && o.collapsed.contains(g.key);
        const bool earlierOpen = o.openEarlier.contains(g.key);

        QVariantMap header = blankRow(g);
        header["kind"] = QStringLiteral("project");
        header["id"] = QStringLiteral("project:") + g.key;
        header["cwd"] = g.chats.first().map.value("cwd");
        header["updatedMs"] = double(g.newest);
        header["needCount"] = need;
        header["workCount"] = work;
        header["chatCount"] = int(g.chats.size());
        header["collapsed"] = collapsed;
        header["earlierCount"] = int(earlier.size());
        header["earlierOpen"] = earlierOpen;
        out << header;

        if (collapsed) {
            // Folded shut, but the chat you have open stays in view.
            for (const Chat &c : std::as_const(shown))
                if (!o.current.isEmpty() && c.map.value("file").toString() == o.current)
                    addChat(out, g, c, false, o);
            continue;
        }
        for (const Chat &c : std::as_const(shown))
            addChat(out, g, c, false, o);
        if (earlier.isEmpty())
            continue;
        QVariantMap fold = blankRow(g);
        fold["kind"] = QStringLiteral("earlier");
        fold["id"] = QStringLiteral("earlier:") + g.key;
        fold["earlierCount"] = int(earlier.size());
        fold["earlierOpen"] = earlierOpen;
        out << fold;
        if (earlierOpen)
            for (const Chat &c : std::as_const(earlier))
                addChat(out, g, c, true, o);
    }
    return out;
}

QVariantList ChatList::rows(const QVariantList &sessions, const QVariantMap &options) const {
    Options o;
    o.query = options.value("query").toString();
    o.running = setOf(options.value("running"));
    o.asking = setOf(options.value("asking"));
    o.collapsed = setOf(options.value("collapsed"));
    o.openEarlier = setOf(options.value("openEarlier"));
    const QVariantMap toggles = options.value("agentToggles").toMap();
    for (auto it = toggles.cbegin(); it != toggles.cend(); ++it)
        o.agentToggles.insert(it.key(), it.value().toBool());
    o.current = options.value("current").toString();
    o.now = options.contains("now") ? qint64(options.value("now").toDouble()) : QDateTime::currentMSecsSinceEpoch();
    return layout(sessions, o);
}
