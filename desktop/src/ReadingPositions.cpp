// SPDX-License-Identifier: GPL-3.0-or-later
#include "ReadingPositions.h"

#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSettings>

#include <algorithm>
#include <cmath>

namespace {

const auto kKey = QStringLiteral("readingPositions");

QString keyFor(const QUrl &file)
{
    return file.isLocalFile() ? QDir::cleanPath(QFileInfo(file.toLocalFile()).absoluteFilePath()) : QString();
}

QJsonObject load()
{
    return QJsonDocument::fromJson(QSettings().value(kKey).toByteArray()).object();
}

} // namespace

ReadingPositions *ReadingPositions::instance()
{
    static ReadingPositions *positions = new ReadingPositions;
    return positions;
}

ReadingPositions *ReadingPositions::create(QQmlEngine *, QJSEngine *engine)
{
    ReadingPositions *positions = instance();
    engine->setObjectOwnership(positions, QJSEngine::CppOwnership);
    return positions;
}

QVariantMap ReadingPositions::position(const QUrl &file) const
{
    const QString key = keyFor(file);
    if (key.isEmpty())
        return {};
    const QJsonObject entry = load().value(key).toObject();
    if (!entry.contains(QStringLiteral("page")))
        return {};
    return {{QStringLiteral("page"), entry.value(QStringLiteral("page")).toInt()},
            {QStringLiteral("y"), entry.value(QStringLiteral("y")).toDouble()}};
}

void ReadingPositions::setPosition(const QUrl &file, int page, double y)
{
    const QString key = keyFor(file);
    if (key.isEmpty() || page < 0)
        return;
    QJsonObject all = load();
    const QJsonObject old = all.value(key).toObject();
    const double rounded = std::round(std::max(0.0, y));
    if (old.value(QStringLiteral("page")).toInt(-1) == page && old.value(QStringLiteral("y")).toDouble(-1) == rounded)
        return;
    all.insert(key, QJsonObject{{QStringLiteral("page"), page},
                                {QStringLiteral("y"), rounded},
                                {QStringLiteral("at"), QDateTime::currentSecsSinceEpoch()}});

    // Only the most recently read files are kept.
    if (all.size() > kLimit) {
        QList<std::pair<qint64, QString>> byAge;
        for (auto it = all.constBegin(); it != all.constEnd(); ++it)
            byAge.append({it.value().toObject().value(QStringLiteral("at")).toInteger(), it.key()});
        std::sort(byAge.begin(), byAge.end());
        for (qsizetype i = 0; i < byAge.size() - kLimit; ++i)
            all.remove(byAge.at(i).second);
    }
    QSettings().setValue(kKey, QJsonDocument(all).toJson(QJsonDocument::Compact));
}
