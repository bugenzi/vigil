#pragma once

#include <QObject>
#include <QRectF>
#include <QStringList>
#include <QVariantList>

// A project's files as a calm map: folders as blocks, sized by how many
// files they hold, laid out to fill the space. Big repos stay fast: git's
// own file list is used when there is one (so .gitignore is honoured),
// the count is capped, and at most kMaxBlocks blocks are made.
class ProjectMap : public QObject {
    Q_OBJECT
    // The project folder. Setting it rescans.
    Q_PROPERTY(QString root READ root WRITE setRoot NOTIFY changed)
    // The map's width / height; changing it only re-lays the blocks.
    Q_PROPERTY(double aspect READ aspect WRITE setAspect NOTIFY changed)
    // Blocks, biggest first:
    //   dir    folder relative to root ("src/board"), "" for files at the top,
    //          "…" for the smaller folders grouped together
    //   label  what to call it ("src/board", "top level", "other folders")
    //   count  files in it
    //   files  its files, absolute paths, sorted by name, at most kMaxFilesPerBlock
    //   x y w h  where it goes, 0..1 of the map's width and height
    Q_PROPERTY(QVariantList blocks READ blocks NOTIFY changed)
    Q_PROPERTY(int fileCount READ fileCount NOTIFY changed)
    // More files than kMaxFiles: only the first ones are mapped.
    Q_PROPERTY(bool truncated READ truncated NOTIFY changed)
    // Files are being listed (on a worker thread, so the window never waits).
    Q_PROPERTY(bool loading READ loading NOTIFY changed)

public:
    static constexpr int kMaxFiles = 6000;
    static constexpr int kMaxBlocks = 12;
    static constexpr int kMaxFilesPerBlock = 400;

    explicit ProjectMap(QObject *parent = nullptr);

    QString root() const { return m_root; }
    void setRoot(const QString &root);
    double aspect() const { return m_aspect; }
    void setAspect(double aspect);
    QVariantList blocks() const { return m_blocks; }
    int fileCount() const { return m_fileCount; }
    bool truncated() const { return m_truncated; }
    bool loading() const { return m_loading; }

    // Rescans the same root (files added or removed), in the background.
    Q_INVOKABLE void refresh();
    // The block a file belongs to (its index in blocks), or -1.
    Q_INVOKABLE int blockOf(const QString &path) const;

    // ---- The parts, public for tests ------------------------------------
    // Files under root, relative paths: git ls-files when root is in a git
    // work tree, else a walk that skips hidden folders and build output.
    static QStringList listFiles(const QString &root, int cap, bool *truncated);
    struct Group {
        QString dir;
        QStringList files;  // relative paths
    };
    // Files grouped by top folder; a folder holding most of the project is
    // split one level deeper so the map says something. At most `maxBlocks`,
    // the smallest merged into one "…" group.
    static QList<Group> group(const QStringList &files, int maxBlocks);
    // Rectangles filling the unit square for `weights` (largest first),
    // squarified so blocks stay close to square and readable. `aspect` is
    // the map's width / height.
    static QList<QRectF> treemap(const QList<double> &weights, double aspect);

signals:
    void changed();

private:
    void layout();
    QString m_root;
    double m_aspect = 1.6;
    QList<Group> m_groups;
    QVariantList m_blocks;
    QHash<QString, int> m_blockOf;
    int m_fileCount = 0;
    bool m_truncated = false;
    bool m_loading = false;
    int m_generation = 0;  // newest scan; older results are dropped
};
