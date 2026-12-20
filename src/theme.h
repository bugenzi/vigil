#pragma once

#include <QFileSystemWatcher>
#include <QObject>
#include <QProcess>
#include <QStringList>
#include <QVariantMap>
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
    // Colours for kinds of steps and for code, from the theme's palette,
    // each lifted until it reads as text (WCAG AA, 4.5:1) on Vigil's
    // lightest surface: run (green), edit (blue), read (cyan), agent
    // (magenta), web (orange: yellow and red mixed, so it isn't "needs
    // you"), and for code keyword (magenta), string (green), number
    // (orange). A colour close to grey is replaced by a calm built-in hue.
    // Always beside a word or a shape.
    Q_PROPERTY(QVariantMap ink READ ink NOTIFY changed)

public:
    explicit Theme(const QString &currentDirectory = {}, QObject *parent = nullptr, const QString &hyprctl = {});
    ~Theme() override;

    QString accent() const { return m_accent; }
    QString accentForeground() const;
    int radius() const { return m_radius; }
    QString attention() const { return m_attention; }
    QStringList palette() const { return m_palette; }
    QVariantMap ink() const { return m_ink; }

    static QString readAccent(const QString &path);
    // One `key = "#rrggbb"` from colors.toml, or `fallback`.
    static QString readColor(const QString &path, const QString &key, const QString &fallback);
    // The project colours from colors.toml: blue, green, magenta, cyan, red
    // and their bright forms, in that order, keeping only distinct ones
    // with a contrast of at least 3:1 on the theme's background. Fewer than
    // three: a calm built-in set instead.
    static QStringList readPalette(const QString &path);
    // Close to grey (HSL saturation under 0.25): such a palette colour
    // gives way to a calm built-in hue in `readInk`.
    static bool greyish(const QString &color);
    static QVariantMap readInk(const QString &path);
    // `color` mixed toward white just enough to reach `ratio` on `background`.
    static QString readable(const QString &color, const QString &background, double ratio);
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
    QVariantMap m_ink;
    QFileSystemWatcher m_watcher;
    QTimer m_debounce;
    QString m_hyprctl;
    int m_radius = 0;
    QProcess m_roundingProcess;
    QTimer m_roundingPoll, m_roundingTimeout;
};
