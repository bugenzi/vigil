#pragma once

#include <QDate>
#include <QObject>
#include <QVariantMap>

// How much you have used Claude Code, read from the `usage` Claude Code
// writes on each of its replies in ~/.claude/projects/**.jsonl. No network
// calls, and no plan limits: Claude Code keeps those to itself.
class Usage : public QObject {
    Q_OBJECT
    // The last report (see `scan`), or empty before the first one.
    Q_PROPERTY(QVariantMap report READ report NOTIFY changed)
    // True while a scan runs in the background.
    Q_PROPERTY(bool busy READ busy NOTIFY changed)

public:
    explicit Usage(const QString &projectsDir = {}, QObject *parent = nullptr);

    QVariantMap report() const { return m_report; }
    bool busy() const { return m_busy; }
    // Reads the logs again, off the main thread; `changed` fires when done.
    Q_INVOKABLE void refresh();

    // The whole report, for `today` (local time) and the six days before:
    //   today, week   {input, output, cacheRead, cacheWrite, replies}
    //   days          seven {date ("2026-12-20"), input, output, ...},
    //                 oldest first, today last
    //   projects      this week by project, most first (at most 12):
    //                 {project, cwd, input, output, cacheRead, cacheWrite, replies}
    //   chats         this week by chat, most first (at most 12): the same
    //                 plus id (a helper agent counts for its chat)
    //   models        this week by model, most output first: the same plus
    //                 model ("claude-opus-5-5")
    //   files         how many logs were read
    // Each reply counts once, even when Claude Code writes it on several
    // lines (one per part); "most" means input + output.
    static QVariantMap scan(const QString &projectsDir, const QDate &today);

signals:
    void changed();

private:
    QString m_dir;
    QVariantMap m_report;
    bool m_busy = false;
};
