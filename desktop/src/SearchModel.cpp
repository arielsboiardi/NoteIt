// SPDX-License-Identifier: GPL-3.0-or-later
#include "SearchModel.h"

#include <QPointer>
#include <QRectF>
#include <QVariantMap>

SearchModel::SearchModel(QObject *parent)
    : QAbstractListModel(parent)
{
    m_pool.setMaxThreadCount(1);
}

SearchModel::~SearchModel()
{
    ++*m_generation;
    m_pool.clear();
    m_pool.waitForDone();
}

void SearchModel::setEngine(std::shared_ptr<MuDocument> engine)
{
    m_engine = std::move(engine);
    const QString query = m_query;
    m_query.clear();
    setQuery(query);
}

int SearchModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_results.size());
}

QVariant SearchModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_results.size())
        return {};
    const Result &result = m_results.at(index.row());
    switch (role) {
    case PageRole:
        return result.page;
    case TopRole:
        return result.hit.rects.isEmpty() ? 0.0 : result.hit.rects.first().top();
    case ContextRole: {
        // Rich text with the match in bold.
        const QString &text = result.hit.context;
        if (result.hit.matchStart < 0)
            return text.toHtmlEscaped();
        return text.left(result.hit.matchStart).toHtmlEscaped() + QStringLiteral("<b>")
               + text.mid(result.hit.matchStart, result.hit.matchLength).toHtmlEscaped() + QStringLiteral("</b>")
               + text.mid(result.hit.matchStart + result.hit.matchLength).toHtmlEscaped();
    }
    default:
        return {};
    }
}

QHash<int, QByteArray> SearchModel::roleNames() const
{
    return {{PageRole, "page"}, {ContextRole, "context"}, {TopRole, "top"}};
}

void SearchModel::setQuery(const QString &query)
{
    if (query == m_query)
        return;
    m_query = query;
    emit queryChanged();

    const int generation = ++*m_generation;
    m_pool.clear();
    beginResetModel();
    m_results.clear();
    m_byPage.clear();
    endResetModel();
    m_current = -1;
    emit countChanged();
    emit currentIndexChanged();
    ++m_revision;
    emit revisionChanged();

    const QString needle = query.simplified();
    if (!m_engine || needle.size() < 2) {
        if (m_searching) {
            m_searching = false;
            emit searchingChanged();
        }
        return;
    }

    m_searching = true;
    emit searchingChanged();
    const auto engine = m_engine;
    const auto current = m_generation;
    QPointer<SearchModel> self(this);
    m_pool.start([engine, needle, generation, current, self] {
        const int pages = engine->pageCount();
        for (int page = 0; page < pages; ++page) {
            if (current->load() != generation)
                return;
            const QList<MuDocument::SearchHit> hits = engine->search(page, needle);
            if (!hits.isEmpty()) {
                QMetaObject::invokeMethod(self, [self, generation, page, hits] {
                    if (self)
                        self->addPage(generation, page, hits);
                }, Qt::QueuedConnection);
            }
        }
        QMetaObject::invokeMethod(self, [self, generation] {
            if (self)
                self->finish(generation);
        }, Qt::QueuedConnection);
    });
}

void SearchModel::addPage(int generation, int page, const QList<MuDocument::SearchHit> &hits)
{
    if (generation != m_generation->load())
        return;
    const int first = int(m_results.size());
    beginInsertRows({}, first, first + int(hits.size()) - 1);
    for (const MuDocument::SearchHit &hit : hits) {
        m_byPage[page].append(int(m_results.size()));
        m_results.append(Result{page, hit});
    }
    endInsertRows();
    emit countChanged();
    ++m_revision;
    emit revisionChanged();
}

void SearchModel::finish(int generation)
{
    if (generation != m_generation->load())
        return;
    m_searching = false;
    emit searchingChanged();
}

void SearchModel::setCurrentIndex(int index)
{
    index = qBound(-1, index, int(m_results.size()) - 1);
    if (index == m_current)
        return;
    m_current = index;
    emit currentIndexChanged();
    ++m_revision;
    emit revisionChanged();
}

QVariantList SearchModel::rectsOnPage(int page) const
{
    QVariantList rects;
    for (int i : m_byPage.value(page)) {
        for (const QRectF &rect : m_results.at(i).hit.rects) {
            rects.append(QVariantMap{{QStringLiteral("x"), rect.x()},
                                     {QStringLiteral("y"), rect.y()},
                                     {QStringLiteral("width"), rect.width()},
                                     {QStringLiteral("height"), rect.height()},
                                     {QStringLiteral("current"), i == m_current}});
        }
    }
    return rects;
}

QVariantMap SearchModel::location(int index) const
{
    if (index < 0 || index >= m_results.size())
        return {};
    const Result &result = m_results.at(index);
    return {{QStringLiteral("page"), result.page},
            {QStringLiteral("top"), result.hit.rects.isEmpty() ? 0.0 : result.hit.rects.first().top()}};
}
