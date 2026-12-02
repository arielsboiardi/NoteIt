// SPDX-License-Identifier: GPL-3.0-or-later
#include "RecentFiles.h"

#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSettings>
#include <QUrl>

namespace {

const auto kKey = QStringLiteral("recentFiles");

QString relativeDate(const QDateTime &when)
{
    const qint64 seconds = when.secsTo(QDateTime::currentDateTime());
    if (seconds < 60)
        return QObject::tr("just now");
    if (seconds < 3600)
        return QObject::tr("%n minute(s) ago", nullptr, int(seconds / 60));
    if (seconds < 86400)
        return QObject::tr("%n hour(s) ago", nullptr, int(seconds / 3600));
    const qint64 days = when.date().daysTo(QDate::currentDate());
    if (days <= 1)
        return QObject::tr("yesterday");
    if (days < 7)
        return QObject::tr("%n day(s) ago", nullptr, int(days));
    if (days < 31)
        return QObject::tr("%n week(s) ago", nullptr, int(days / 7));
    return QLocale().toString(when.date(), QLocale::ShortFormat);
}

QString folderName(const QString &path)
{
    QString folder = QFileInfo(path).absolutePath();
    const QString home = QDir::homePath();
    if (folder.startsWith(home))
        folder = QStringLiteral("~") + folder.mid(home.size());
    return QFileInfo(folder).fileName().isEmpty() ? folder : QFileInfo(folder).fileName();
}

} // namespace

RecentFiles::RecentFiles(QObject *parent)
    : QAbstractListModel(parent)
{
    load();
    refilter();
}

int RecentFiles::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_visible.size());
}

QVariant RecentFiles::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_visible.size())
        return {};
    const Entry &entry = m_entries.at(m_visible.at(index.row()));
    switch (role) {
    case PathRole:
        return entry.path;
    case UrlRole:
        return QUrl::fromLocalFile(entry.path);
    case NameRole:
        return QFileInfo(entry.path).completeBaseName();
    case FolderRole:
        return folderName(entry.path);
    case MissingRole:
        return entry.missing;
    case SubtitleRole:
        return entry.missing ? tr("Not found · %1").arg(folderName(entry.path))
                             : tr("%1 · opened %2").arg(folderName(entry.path), relativeDate(entry.lastOpened));
    default:
        return {};
    }
}

QHash<int, QByteArray> RecentFiles::roleNames() const
{
    return {{PathRole, "path"}, {UrlRole, "url"}, {NameRole, "name"}, {FolderRole, "folder"},
            {SubtitleRole, "subtitle"}, {MissingRole, "missing"}};
}

void RecentFiles::setFilter(const QString &filter)
{
    if (filter == m_filter)
        return;
    m_filter = filter;
    refilter();
    emit filterChanged();
}

void RecentFiles::add(const QString &path)
{
    const QString clean = QDir::cleanPath(QFileInfo(path).absoluteFilePath());
    for (int i = 0; i < m_entries.size(); ++i) {
        if (m_entries[i].path == clean) {
            m_entries.removeAt(i);
            break;
        }
    }
    m_entries.prepend(Entry{clean, QDateTime::currentDateTime(), false});
    while (m_entries.size() > kLimit)
        m_entries.removeLast();
    save();
    refilter();
}

void RecentFiles::remove(const QString &path)
{
    for (int i = 0; i < m_entries.size(); ++i) {
        if (m_entries[i].path == path) {
            m_entries.removeAt(i);
            save();
            refilter();
            return;
        }
    }
}

void RecentFiles::clear()
{
    m_entries.clear();
    save();
    refilter();
}

QStringList RecentFiles::paths(int limit) const
{
    QStringList result;
    for (const Entry &entry : m_entries) {
        if (result.size() >= limit)
            break;
        result.append(entry.path);
    }
    return result;
}

void RecentFiles::load()
{
    const QJsonArray array = QJsonDocument::fromJson(QSettings().value(kKey).toByteArray()).array();
    for (const QJsonValue &value : array) {
        const QJsonObject object = value.toObject();
        Entry entry;
        entry.path = object.value(QStringLiteral("path")).toString();
        entry.lastOpened = QDateTime::fromString(object.value(QStringLiteral("lastOpened")).toString(), Qt::ISODate);
        if (!entry.path.isEmpty())
            m_entries.append(entry);
    }
}

void RecentFiles::save() const
{
    QJsonArray array;
    for (const Entry &entry : m_entries) {
        array.append(QJsonObject{{QStringLiteral("path"), entry.path},
                                 {QStringLiteral("lastOpened"), entry.lastOpened.toString(Qt::ISODate)}});
    }
    QSettings().setValue(kKey, QJsonDocument(array).toJson(QJsonDocument::Compact));
}

void RecentFiles::refilter()
{
    for (Entry &entry : m_entries)
        entry.missing = !QFileInfo::exists(entry.path);

    const QStringList words = m_filter.toLower().split(QLatin1Char(' '), Qt::SkipEmptyParts);
    beginResetModel();
    m_visible.clear();
    for (int i = 0; i < m_entries.size(); ++i) {
        const QString haystack = (QFileInfo(m_entries[i].path).completeBaseName() + QLatin1Char(' ')
                                  + folderName(m_entries[i].path)).toLower();
        bool matches = true;
        for (const QString &word : words)
            matches = matches && haystack.contains(word);
        if (matches)
            m_visible.append(i);
    }
    endResetModel();
    emit changed();
}
