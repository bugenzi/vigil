// Theme watching follows Omacut (MIT, David Heinemeier Hansson).
#include "theme.h"

#include <QColor>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QStandardPaths>
#include <algorithm>
#include <cmath>

Theme::Theme(const QString &directory, QObject *parent, const QString &hyprctl)
    : QObject(parent),
      m_directory(directory.isEmpty() ? QDir::homePath() + "/.local/state/omarchy/current" : directory) {
    m_debounce.setSingleShot(true);
    m_debounce.setInterval(80);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] { m_debounce.start(); });
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this] { m_debounce.start(); });
    connect(&m_debounce, &QTimer::timeout, this, &Theme::reload);

    // Corners follow Hyprland's effective rounding, which themes and personal
    // overrides can both set, so ask hyprctl rather than reading its config.
    // Without Hyprland the corners stay sharp, like Omarchy's default.
    m_hyprctl = !hyprctl.isEmpty() ? hyprctl
              : directory.isEmpty() && !qEnvironmentVariableIsEmpty("HYPRLAND_INSTANCE_SIGNATURE")
                  ? QStandardPaths::findExecutable("hyprctl") : QString();
    m_roundingTimeout.setSingleShot(true);
    m_roundingTimeout.setInterval(500);
    connect(&m_roundingTimeout, &QTimer::timeout, &m_roundingProcess, &QProcess::kill);
    connect(&m_roundingProcess, &QProcess::errorOccurred, this, [this] { m_roundingTimeout.stop(); });
    connect(&m_roundingProcess, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
        m_roundingTimeout.stop();
        const auto value = QJsonDocument::fromJson(m_roundingProcess.readAllStandardOutput()).object().value("int");
        if (code != 0 || status != QProcess::NormalExit || !value.isDouble() || value.toInt(-1) < 0)
            return;
        if (value.toInt() != m_radius) {
            m_radius = value.toInt();
            emit changed();
        }
    });
    m_roundingPoll.setInterval(1000);
    connect(&m_roundingPoll, &QTimer::timeout, this, &Theme::refreshRounding);
    if (!m_hyprctl.isEmpty())
        m_roundingPoll.start();
    reload();
}

Theme::~Theme() {
    if (m_roundingProcess.state() != QProcess::NotRunning) {
        m_roundingProcess.kill();
        m_roundingProcess.waitForFinished(1000);
    }
}

void Theme::refreshRounding() {
    if (m_hyprctl.isEmpty() || m_roundingProcess.state() != QProcess::NotRunning)
        return;
    m_roundingProcess.start(m_hyprctl, {"-j", "getoption", "decoration:rounding"});
    m_roundingTimeout.start();
}

QString Theme::readAccent(const QString &path) { return readColor(path, "accent", "#FFD60A"); }

QString Theme::readColor(const QString &path, const QString &key, const QString &fallback) {
    QFile file(path);
    if (file.open(QIODevice::ReadOnly)) {
        const QRegularExpression expression("^\\s*" + QRegularExpression::escape(key)
                                                + R"re(\s*=\s*["'](#[0-9a-fA-F]{6})["'])re",
                                            QRegularExpression::MultilineOption);
        const auto match = expression.match(QString::fromUtf8(file.readAll()));
        if (match.hasMatch())
            return match.captured(1);
    }
    return fallback;
}

namespace {
// WCAG relative luminance.
double luminance(const QColor &c) {
    auto linear = [](double v) { return v <= .04045 ? v / 12.92 : std::pow((v + .055) / 1.055, 2.4); };
    return .2126 * linear(c.redF()) + .7152 * linear(c.greenF()) + .0722 * linear(c.blueF());
}
} // namespace

// Black or white, whichever reads on the accent.
QString Theme::accentForeground() const {
    return luminance(QColor(m_accent)) > .179 ? "black" : "white";
}

double Theme::contrast(const QString &a, const QString &b) {
    const double la = luminance(QColor(a)), lb = luminance(QColor(b));
    return (std::max(la, lb) + .05) / (std::min(la, lb) + .05);
}

QString Theme::readable(const QString &color, const QString &background, double ratio) {
    const QColor c(color);
    for (int step = 0; step <= 20; ++step) {
        const double t = step / 20.0;
        const QColor mixed = QColor::fromRgbF(c.redF() + (1 - c.redF()) * t, c.greenF() + (1 - c.greenF()) * t,
                                              c.blueF() + (1 - c.blueF()) * t);
        if (contrast(mixed.name(), background) >= ratio)
            return mixed.name();
    }
    return QStringLiteral("#ffffff");
}

bool Theme::greyish(const QString &color) {
    return QColor(color).hslSaturationF() < 0.25;
}

QVariantMap Theme::readInk(const QString &path) {
    // Vigil's lightest surface (Style.raised): text that reads there reads
    // everywhere in the app.
    const QString surface = QStringLiteral("#191e22");
    // A grey theme's "green" is grey, which marks nothing. Each colour
    // that is close to grey falls back, on its own, to a calm built-in hue,
    // so a partly colourful theme keeps the hues it has.
    auto own = [](const QString &color, const char *calm) {
        return greyish(color) ? QString::fromLatin1(calm) : color;
    };
    auto pick = [&](const char *key, const char *calm) {
        return readable(own(readColor(path, key, calm), calm), surface, 4.5);
    };
    const QColor yellow(readColor(path, "yellow", "#e0af68")), red(readColor(path, "red", "#f7768e"));
    const QString orange = QColor::fromRgbF((yellow.redF() + red.redF()) / 2, (yellow.greenF() + red.greenF()) / 2,
                                            (yellow.blueF() + red.blueF()) / 2).name();
    const QString web = readable(own(orange, "#d4a373"), surface, 4.5);
    return {{"run", pick("green", "#8fbc8b")},   {"edit", pick("blue", "#86a8d8")},
            {"read", pick("cyan", "#7fbfc6")},   {"agent", pick("magenta", "#b59bd3")},
            {"web", web},                        {"keyword", pick("magenta", "#b59bd3")},
            {"string", pick("green", "#8fbc8b")}, {"number", web}};
}

QStringList Theme::readPalette(const QString &path) {
    // Vigil's own panel colour, when the theme names no background.
    const QString background = readColor(path, "background", "#13171a");
    QStringList out;
    for (const char *key : {"blue", "green", "magenta", "cyan", "red", "bright_blue", "bright_green",
                            "bright_magenta", "bright_cyan", "bright_red"}) {
        const QString c = readColor(path, key, {}).toLower();
        if (!c.isEmpty() && !out.contains(c) && contrast(c, background) >= 3.0)
            out << c;
    }
    if (out.size() < 3)
        out = {"#7ea6d8", "#86c29b", "#b59ad6", "#78c2c2", "#d68f9e", "#9fb0c2"};
    return out;
}

void Theme::reload() {
    refreshRounding();
    const auto paths = m_watcher.files() + m_watcher.directories();
    if (!paths.isEmpty())
        m_watcher.removePaths(paths);

    // A theme switch replaces symlinks and files, so watch the parents too and
    // re-arm after every change. Watching the nearest existing ancestor means
    // installing Omarchy later works without restarting the app.
    QString ancestor = m_directory;
    while (!QFileInfo::exists(ancestor) && ancestor != "/")
        ancestor = QFileInfo(ancestor).absolutePath();
    QStringList candidates{ancestor, QFileInfo(ancestor).absolutePath(), m_directory,
                           m_directory + "/theme", m_directory + "/theme/colors.toml"};
    candidates.removeDuplicates();
    for (const auto &path : candidates)
        if (QFileInfo::exists(path))
            m_watcher.addPath(path);

    const auto accent = readAccent(m_directory + "/theme/colors.toml");
    const auto attention = readColor(m_directory + "/theme/colors.toml", "yellow", "#E5C07B");
    const auto palette = readPalette(m_directory + "/theme/colors.toml");
    const auto ink = readInk(m_directory + "/theme/colors.toml");
    if (accent != m_accent || attention != m_attention || palette != m_palette || ink != m_ink) {
        m_ink = ink;
        m_accent = accent;
        m_attention = attention;
        m_palette = palette;
        emit changed();
    }
}
