#include "images.h"

#include <QBuffer>
#include <QCryptographicHash>
#include <QDir>
#include <QFileInfo>
#include <QImageReader>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>

namespace Images {

namespace {
bool saneHeader(QImageReader &reader) {
    if (!reader.canRead())
        return false;
    const QSize size = reader.size();
    // Some formats don't say their size up front; the file size check
    // already bounds them.
    return !size.isValid() || (size.width() > 0 && size.height() > 0 && size.width() <= kMaxSide
                               && size.height() <= kMaxSide);
}
} // namespace

bool isImagePath(const QString &path) {
    static const QSet<QString> kinds{"png", "jpg", "jpeg", "gif", "webp", "svg"};
    return kinds.contains(QFileInfo(path).suffix().toLower());
}

bool usable(const QString &path) {
    if (!isImagePath(path))
        return false;
    const QFileInfo info(path);
    if (!info.isFile() || !info.isReadable() || info.size() <= 0 || info.size() > kMaxBytes)
        return false;
    if (info.suffix().toLower() == "svg")
        return info.size() <= 5 * 1024 * 1024;
    QImageReader reader(path);
    return saneHeader(reader);
}

QStringList pathsIn(const QString &text, const QString &cwd) {
    QStringList out;
    if (text.isEmpty())
        return out;
    // A run of path characters ending in a picture's extension.
    static const QRegularExpression token(R"(((?:file://)?[^\s"'`()\[\]<>|*,;]+\.(?:png|jpe?g|gif|webp|svg))(?![\w/]))",
                                          QRegularExpression::CaseInsensitiveOption);
    for (auto it = token.globalMatch(text); it.hasNext() && out.size() < kMaxPerRow;) {
        QString p = it.next().captured(1);
        if (p.startsWith("file://"))
            p = p.mid(7);
        else if (p.contains("://"))
            continue; // a web address: never fetched
        if (p.startsWith("~/"))
            p = QDir::homePath() + p.mid(1);
        else if (!p.startsWith('/')) {
            if (cwd.isEmpty())
                continue;
            p = QDir(cwd).filePath(p);
        }
        p = QDir::cleanPath(p);
        if (!out.contains(p) && usable(p))
            out << p;
    }
    return out;
}

QString fromBlock(const QJsonObject &block, const QString &cacheDir) {
    const QJsonObject source = block.value("source").toObject();
    if (block.value("type").toString() != "image" || source.value("type").toString() != "base64")
        return {};
    const QString media = source.value("media_type").toString();
    const QString ext = media == "image/png" ? "png" : media == "image/jpeg" ? "jpg"
                      : media == "image/gif" ? "gif" : media == "image/webp" ? "webp" : QString();
    const QByteArray data = source.value("data").toString().toLatin1();
    if (ext.isEmpty() || data.isEmpty() || data.size() / 4 * 3 > kMaxBytes)
        return {};
    const QString name = QString::fromLatin1(QCryptographicHash::hash(data, QCryptographicHash::Sha1).toHex().left(20));
    const QString path = QDir(cacheDir).filePath(name + "." + ext);
    if (QFileInfo::exists(path))
        return path;
    QByteArray bytes = QByteArray::fromBase64(data);
    QBuffer buffer(&bytes);
    buffer.open(QIODevice::ReadOnly);
    QImageReader reader(&buffer);
    if (!saneHeader(reader))
        return {};
    QDir().mkpath(cacheDir);
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly))
        return {};
    file.write(bytes);
    return file.commit() ? path : QString();
}

QString defaultCacheDir() {
    return QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + "/vigil/images";
}

} // namespace Images
