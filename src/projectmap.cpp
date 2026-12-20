#include "projectmap.h"

#include <QCoreApplication>
#include <QDir>
#include <QDirIterator>
#include <QFileInfo>
#include <QHash>
#include <QProcess>
#include <QSet>
#include <QThread>

#include <memory>

#include <algorithm>
#include <cmath>

ProjectMap::ProjectMap(QObject *parent) : QObject(parent) {}

void ProjectMap::setRoot(const QString &root) {
    const QString clean = root.isEmpty() ? QString() : QDir::cleanPath(root);
    if (clean == m_root)
        return;
    m_root = clean;
    // Another project: don't keep showing the old one while this one loads.
    m_groups.clear();
    m_fileCount = 0;
    m_truncated = false;
    layout();
    refresh();
}

void ProjectMap::setAspect(double aspect) {
    if (aspect <= 0.05 || std::abs(aspect - m_aspect) < 0.02)
        return;
    m_aspect = aspect;
    layout();
    emit changed();
}

void ProjectMap::refresh() {
    const int generation = ++m_generation;
    const QString root = m_root;
    if (root.isEmpty() || !QFileInfo(root).isDir()) {
        m_groups.clear();
        m_fileCount = 0;
        m_truncated = false;
        m_loading = false;
        layout();
        emit changed();
        return;
    }
    // git ls-files or a walk can take seconds on a big repo: do it on a
    // worker thread and keep showing the old map (or "Reading files…").
    struct Result {
        QList<Group> groups;
        int count = 0;
        bool truncated = false;
    };
    auto result = std::make_shared<Result>();
    QThread *thread = QThread::create([root, result] {
        const QStringList files = listFiles(root, kMaxFiles, &result->truncated);
        result->count = int(files.size());
        result->groups = group(files, kMaxBlocks);
    });
    connect(thread, &QThread::finished, thread, &QObject::deleteLater);
    // Queued to this object: dropped if the map is gone, ignored if stale.
    connect(thread, &QThread::finished, this, [this, generation, result] {
        if (generation != m_generation)
            return;
        m_groups = result->groups;
        m_fileCount = result->count;
        m_truncated = result->truncated;
        m_loading = false;
        layout();
        emit changed();
    });
    m_loading = true;
    emit changed();
    thread->start(QThread::LowPriority);
}

void ProjectMap::layout() {
    m_blocks.clear();
    m_blockOf.clear();
    if (m_groups.isEmpty())
        return;
    // Every block gets at least a small share, so none is too thin to read.
    double total = 0;
    for (const Group &g : m_groups)
        total += g.files.size();
    QList<double> weights;
    for (const Group &g : m_groups)
        weights << std::max<double>(g.files.size(), total * 0.05);
    const QList<QRectF> rects = treemap(weights, m_aspect);
    const QDir root(m_root);
    for (qsizetype i = 0; i < m_groups.size(); ++i) {
        const Group &g = m_groups.at(i);
        QStringList absolute;
        for (const QString &f : g.files) {
            const QString path = root.filePath(f);
            m_blockOf.insert(path, int(i));
            if (absolute.size() < kMaxFilesPerBlock)
                absolute << path;
        }
        const QString label = g.dir.isEmpty() ? QCoreApplication::translate("ProjectMap", "top level")
                              : g.dir == "…" ? QCoreApplication::translate("ProjectMap", "other folders")
                                             : g.dir;
        const QRectF r = rects.value(i);
        m_blocks << QVariantMap{{"dir", g.dir}, {"label", label}, {"count", int(g.files.size())},
                                {"files", absolute}, {"x", r.x()}, {"y", r.y()}, {"w", r.width()}, {"h", r.height()}};
    }
}

int ProjectMap::blockOf(const QString &path) const {
    return m_blockOf.value(QDir::cleanPath(path), -1);
}

QStringList ProjectMap::listFiles(const QString &root, int cap, bool *truncated) {
    *truncated = false;
    QStringList out;
    QProcess git;
    git.start("git", {"-C", root, "ls-files", "-z", "--cached", "--others", "--exclude-standard"});
    if (git.waitForFinished(4000) && git.exitStatus() == QProcess::NormalExit && git.exitCode() == 0) {
        for (const QByteArray &f : git.readAllStandardOutput().split('\0')) {
            if (f.isEmpty())
                continue;
            if (out.size() >= cap) {
                *truncated = true;
                break;
            }
            out << QString::fromUtf8(f);
        }
        out.sort();
        return out;
    }
    git.kill();
    // Not a git folder: walk it, leaving out what is never source.
    static const QSet<QString> skip{"node_modules", "build", "dist", "target", "out", "venv", "__pycache__",
                                    "vendor", "Pods", "DerivedData"};
    const QDir base(root);
    QDirIterator it(root, QDir::Files | QDir::NoDotAndDotDot, QDirIterator::Subdirectories);
    while (it.hasNext()) {
        const QString path = it.next();
        const QString rel = base.relativeFilePath(path);
        const QStringList parts = rel.split('/');
        bool hidden = false;
        for (qsizetype i = 0; i + 1 < parts.size() && !hidden; ++i)
            hidden = parts.at(i).startsWith('.') || skip.contains(parts.at(i));
        if (hidden)
            continue;
        if (out.size() >= cap) {
            *truncated = true;
            break;
        }
        out << rel;
    }
    out.sort();
    return out;
}

QList<ProjectMap::Group> ProjectMap::group(const QStringList &files, int maxBlocks) {
    const auto top = [](const QString &f, int depth) {
        const QStringList parts = f.split('/');
        if (parts.size() <= 1)
            return QString();
        return parts.mid(0, std::min<qsizetype>(depth, parts.size() - 1)).join('/');
    };
    QMap<QString, QStringList> byDir;
    for (const QString &f : files)
        byDir[top(f, 1)] << f;
    // One folder holding most of the project ("src") says little: split it.
    if (files.size() > 20) {
        for (auto it = byDir.begin(); it != byDir.end(); ++it) {
            if (it.key().isEmpty() || it.value().size() * 2 < files.size())
                continue;
            const QString dir = it.key();
            const QStringList inside = it.value();
            QMap<QString, QStringList> split;
            for (const QString &f : inside)
                split[top(f, 2)] << f;
            if (split.size() < 2)
                break;
            byDir.erase(it);
            for (auto s = split.cbegin(); s != split.cend(); ++s)
                byDir[s.key()] << s.value();
            break;
        }
    }
    QList<Group> groups;
    for (auto it = byDir.cbegin(); it != byDir.cend(); ++it)
        groups << Group{it.key(), it.value()};
    std::stable_sort(groups.begin(), groups.end(),
                     [](const Group &a, const Group &b) { return a.files.size() > b.files.size(); });
    if (groups.size() > maxBlocks) {
        Group rest{QStringLiteral("…"), {}};
        for (qsizetype i = maxBlocks - 1; i < groups.size(); ++i)
            rest.files << groups.at(i).files;
        rest.files.sort();
        groups = groups.mid(0, maxBlocks - 1);
        groups << rest;
    }
    return groups;
}

QList<QRectF> ProjectMap::treemap(const QList<double> &weights, double aspect) {
    QList<QRectF> out;
    double sum = 0;
    for (double w : weights)
        sum += std::max(0.0, w);
    if (sum <= 0 || aspect <= 0)
        return out;
    // Lay out in a aspect × 1 box with areas that add up to it, then scale x.
    const double scale = aspect / sum;
    QRectF free(0, 0, aspect, 1);
    QList<double> row;
    const auto worst = [](const QList<double> &r, double side) {
        double s = 0, lo = 1e300, hi = 0;
        for (double a : r) {
            s += a;
            lo = std::min(lo, a);
            hi = std::max(hi, a);
        }
        if (s <= 0 || lo <= 0)
            return 1e300;
        return std::max(side * side * hi / (s * s), (s * s) / (side * side * lo));
    };
    const auto place = [&](const QList<double> &r) {
        double s = 0;
        for (double a : r)
            s += a;
        if (s <= 0)
            return;
        if (free.width() >= free.height()) {
            const double colW = s / free.height();
            double y = free.y();
            for (double a : r) {
                const double h = a / colW;
                out << QRectF(free.x(), y, colW, h);
                y += h;
            }
            free.setLeft(free.left() + colW);
        } else {
            const double rowH = s / free.width();
            double x = free.x();
            for (double a : r) {
                const double w = a / rowH;
                out << QRectF(x, free.y(), w, rowH);
                x += w;
            }
            free.setTop(free.top() + rowH);
        }
    };
    for (double w : weights) {
        const double a = std::max(0.0, w) * scale;
        const double side = std::min(free.width(), free.height());
        QList<double> next = row;
        next << a;
        if (row.isEmpty() || worst(next, side) <= worst(row, side)) {
            row = next;
        } else {
            place(row);
            row = {a};
        }
    }
    place(row);
    for (QRectF &r : out)
        r = QRectF(r.x() / aspect, r.y(), r.width() / aspect, r.height());
    return out;
}
