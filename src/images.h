#pragma once

#include <QJsonObject>
#include <QString>
#include <QStringList>

// Pictures in a chat: screenshots Claude reads or makes, and ones you paste.
// Only local files you can already read; never anything from the network.
// Every file is checked first (size, and that its header reads as a picture
// of a sane size), so a huge or broken file can't freeze the app.
namespace Images {

constexpr qint64 kMaxBytes = 40LL * 1024 * 1024; // bigger files are skipped
constexpr int kMaxSide = 16384;                   // so are bigger pictures
constexpr int kMaxPerRow = 8;                     // pictures found in one message

// By name: .png .jpg .jpeg .gif .webp .svg
bool isImagePath(const QString &path);
// A readable regular file, not empty, not too big, and (for all but svg)
// its header reads as a picture no wider or taller than kMaxSide.
bool usable(const QString &path);
// Local picture paths named in text: absolute, ~/…, file://…, or relative to
// `cwd`. Only usable ones, in order, each once, at most kMaxPerRow. Web
// addresses are left alone.
QStringList pathsIn(const QString &text, const QString &cwd);
// A message's image block (base64) saved once to `cacheDir`, named by its
// content, and that path; "" when it isn't a usable picture.
QString fromBlock(const QJsonObject &block, const QString &cacheDir);
// ~/.cache/vigil/images
QString defaultCacheDir();

} // namespace Images
