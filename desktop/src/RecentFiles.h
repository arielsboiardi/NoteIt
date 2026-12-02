// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QAbstractListModel>
#include <QDateTime>
#include <QSet>
#include <QtQml/qqmlregistration.h>

/// Recently opened files, most recent first, persisted in the settings ("recentFiles").
/// `filter` narrows the list to entries whose name and folder contain every word typed.
class RecentFiles : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("Owned by Workspace")

    Q_PROPERTY(QString filter READ filter WRITE setFilter NOTIFY filterChanged)
    Q_PROPERTY(int totalCount READ totalCount NOTIFY changed)
    Q_PROPERTY(int count READ rowCount NOTIFY changed)

public:
    enum Role { PathRole = Qt::UserRole + 1, NameRole, FolderRole, SubtitleRole, MissingRole, UrlRole };

    static constexpr int kLimit = 60;

    explicit RecentFiles(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString filter() const { return m_filter; }
    void setFilter(const QString &filter);
    int totalCount() const { return int(m_entries.size()); }

    void add(const QString &path);
    Q_INVOKABLE void remove(const QString &path);
    Q_INVOKABLE void clear();
    /// The paths in order (for the File ▸ Open Recent menu).
    Q_INVOKABLE QStringList paths(int limit) const;

signals:
    void filterChanged();
    void changed();

private:
    struct Entry
    {
        QString path;
        QDateTime lastOpened;
        bool missing = false;
    };

    void load();
    void save() const;
    void refilter();

    QList<Entry> m_entries;
    QList<int> m_visible; ///< indices into m_entries that match the filter
    QString m_filter;
};
