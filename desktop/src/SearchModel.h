// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "engine/MuDocument.h"

#include <QAbstractListModel>
#include <QHash>
#include <QPointer>
#include <QThreadPool>
#include <QtQml/qqmlregistration.h>

#include <atomic>
#include <memory>

class PdfDocument;

/// Searches the whole document in the background as the query changes. Results arrive
/// page by page; all matches are highlighted on the pages, the current one more strongly.
class SearchModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("Provided by PdfDocument")

    Q_PROPERTY(QString query READ query WRITE setQuery NOTIFY queryChanged)
    Q_PROPERTY(bool searching READ searching NOTIFY searchingChanged)
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)
    Q_PROPERTY(int currentIndex READ currentIndex WRITE setCurrentIndex NOTIFY currentIndexChanged)
    /// Bumped when highlights change, for bindings that call rectsOnPage().
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)

public:
    enum Role { PageRole = Qt::UserRole + 1, ContextRole, TopRole };

    explicit SearchModel(QObject *parent = nullptr);
    ~SearchModel() override;

    void setEngine(std::shared_ptr<MuDocument> engine);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString query() const { return m_query; }
    void setQuery(const QString &query);
    bool searching() const { return m_searching; }
    int currentIndex() const { return m_current; }
    void setCurrentIndex(int index);
    int revision() const { return m_revision; }

    /// Where result `index` is: { page, top } (top in page points), or {} if out of range.
    Q_INVOKABLE QVariantMap location(int index) const;
    /// Highlight rectangles on `page` in page points: a list of {x, y, width, height, current}.
    Q_INVOKABLE QVariantList rectsOnPage(int page) const;

signals:
    void queryChanged();
    void searchingChanged();
    void countChanged();
    void currentIndexChanged();
    void revisionChanged();

private:
    struct Result
    {
        int page;
        MuDocument::SearchHit hit;
    };

    void addPage(int generation, int page, const QList<MuDocument::SearchHit> &hits);
    void finish(int generation);

    std::shared_ptr<MuDocument> m_engine;
    QString m_query;
    QList<Result> m_results;
    QHash<int, QList<int>> m_byPage; ///< page → indices into m_results
    int m_current = -1;
    bool m_searching = false;
    int m_revision = 0;
    std::shared_ptr<std::atomic_int> m_generation = std::make_shared<std::atomic_int>(0);
    QThreadPool m_pool;
};
