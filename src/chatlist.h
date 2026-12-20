#pragma once

#include <QHash>
#include <QObject>
#include <QSet>
#include <QString>
#include <QVariantList>

// Lays out the chat list in the sidebar: chats grouped by project, the
// groups and the chats inside them ordered by what needs you, and old
// chats folded away. Also gives each project a stable monogram ("SA" for
// shop-app) and colour number, so the list and the board match.
//
// The QML side only draws the rows; the ordering lives here so it can be
// tested, and so hundreds of chats cost one C++ pass instead of a JS loop.
class ChatList : public QObject {
    Q_OBJECT

public:
    using QObject::QObject;

    // What the layout needs besides the chats themselves.
    struct Options {
        QString query;                   // search words; "" shows everything
        QSet<QString> running;           // chats Vigil runs itself: working
        QSet<QString> asking;            // chats asking through Vigil's hook
        QSet<QString> collapsed;         // group keys folded shut by hand
        QSet<QString> openEarlier;       // group keys with "Earlier" opened
        QHash<QString, bool> agentToggles; // chat id -> helpers shown, by hand
        QString current;                 // the open chat's file, always shown
        qint64 now = 0;                  // ms since epoch
        qint64 foldAfterMs = 2LL * 24 * 3600 * 1000;
    };

    // The rows, top to bottom. Every row has the same keys (a ListModel
    // needs that):
    //   kind         "project" (a group's header), "chat", "agent" (a
    //                chat's helper, under it) or "earlier" (the fold line)
    //   id           unique per row
    //   group        the group's key: the project's folder, else its name
    //   project, monogram, hue   the group's name, letters and colour number
    //   file, cwd, title, view, doing, updatedMs, live   the chat's
    //   depth        0, or 1 for a helper
    //   chatId       the chat a helper belongs to (its own id for a chat)
    //   agentCount, agentsLive, finished, agentModel   helpers
    //   needCount, workCount, chatCount   the group's counts (headers)
    //   collapsed    the group is folded shut (headers)
    //   earlierCount, earlierOpen   chats in the fold, and whether it is open
    //   folded       this chat sits inside an opened "Earlier"
    //   steps, stepKey, stepWords   a working chat's last few steps: how
    //                many (at most 5), the newest one's id, and their words
    //                one per line, oldest first
    //   stepKinds    those steps' kinds (Ink::kindOf), comma-separated
    static QVariantList layout(const QVariantList &sessions, const Options &options);
    // Same, from QML: `options` holds query (string), running and asking
    // (id lists), collapsed and openEarlier (group key lists),
    // agentToggles (id -> bool), current (file) and now (ms).
    Q_INVOKABLE QVariantList rows(const QVariantList &sessions, const QVariantMap &options) const;

    // A chat's state, as Style.chatState() says it in QML: "working",
    // "waiting", "yourturn", "done" or "idle".
    static QString view(const QVariantMap &session, const QSet<QString> &running, const QSet<QString> &asking);
    // 0 needs you, 1 working, 2 anything else.
    static int rank(const QString &view);

    // One or two capital letters for a project: the first letters of its
    // first two words ("shop-app" -> "SA", "myBlog" -> "MB"), else its first
    // letter ("vigil" -> "V"). "?" when there are no letters or digits.
    Q_INVOKABLE static QString monogram(const QString &project);
    // A number from a group key that is the same on every run and every
    // machine (FNV-1a), for picking the project's colour from the palette.
    Q_INVOKABLE static int hue(const QString &key);
    // A chat's group key: its folder, or its project name without one.
    Q_INVOKABLE static QString groupKey(const QString &cwd, const QString &project);
};
