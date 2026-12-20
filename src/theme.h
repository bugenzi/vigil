#pragma once

#include <QFileSystemWatcher>
#include <QObject>
#include <QProcess>
#include <QStringList>
#include <QTimer>

class Theme : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString accent READ accent NOTIFY changed)
    Q_PROPERTY(QString accentForeground READ accentForeground NOTIFY changed)
    Q_PROPERTY(int radius READ radius NOTIFY changed)
    // The theme's own colour for "look here" (its yellow), for chats that
    // need you. Always paired with a word and a shape, never alone.
    Q_PROPERTY(QString attention READ attention NOTIFY changed)
    // Colours for telling projects apart, from the theme's own palette:
    // the ones that read on the background, never its yellow (that means
    // "needs you"). Always beside a project's name and monogram.
    Q_PROPERTY(QStringList palette READ palette NOTIFY changed)

public:
    explicit Theme(const QString &currentDirectory = {}, QObject *parent = nullptr, const QString &hyprctl = {});
    ~Theme() override;

    QString accent() const { return m_accent; }
    QString accentForeground() const;
    int radius() const { return m_radius; }
    QString attention() const { return m_attention; }
    QStringList palette() const { return m_palette; }

    static QString readAccent(const QString &path);
    // One `key = "#rrggbb"` from colors.toml, or `fallback`.
    static QString readColor(const QString &path, const QString &key, const QString &fallback);
    // The project colours from colors.toml: blue, green, magenta, cyan, red
    // and their bright forms, in that order, keeping only distinct ones
    // with a contrast of at least 3:1 on the theme's background. Fewer than
    // three: a calm built-in set instead.
    static QStringList readPalette(const QString &path);
    // WCAG contrast ratio between two colours (1 to 21).
    static double contrast(const QString &a, const QString &b);

signals:
    void changed();

private:
    void reload();
    void refreshRounding();

    QString m_directory;
    QString m_accent = "#FFD60A";
    QString m_attention = "#E5C07B";
    QStringList m_palette;
    QFileSystemWatcher m_watcher;
    QTimer m_debounce;
    QString m_hyprctl;
    int m_radius = 0;
    QProcess m_roundingProcess;
    QTimer m_roundingPoll, m_roundingTimeout;
};
