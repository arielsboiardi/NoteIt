// SPDX-License-Identifier: GPL-3.0-or-later
#include "OutlineModel.h"

OutlineModel::OutlineModel(QObject *parent)
    : QAbstractListModel(parent)
{
}

void OutlineModel::setItems(std::vector<MuDocument::OutlineItem> items)
{
    m_items = std::move(items);
    m_expanded.assign(m_items.size(), false);
    rebuild();
    emit reset();
}

int OutlineModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_rows.size());
}

QVariant OutlineModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_rows.size())
        return {};
    const int i = m_rows.at(index.row());
    const MuDocument::OutlineItem &item = m_items[std::size_t(i)];
    switch (role) {
    case TitleRole:
        return item.title.isEmpty() ? tr("Untitled") : item.title;
    case PageRole:
        return item.page;
    case YRole:
        return item.y;
    case DepthRole:
        return item.depth;
    case HasChildrenRole:
        return item.hasChildren;
    case ExpandedRole:
        return bool(m_expanded[std::size_t(i)]);
    default:
        return {};
    }
}

QHash<int, QByteArray> OutlineModel::roleNames() const
{
    return {{TitleRole, "title"}, {PageRole, "page"}, {YRole, "targetY"}, {DepthRole, "depth"},
            {HasChildrenRole, "hasChildren"}, {ExpandedRole, "expanded"}};
}

void OutlineModel::toggle(int row)
{
    if (row < 0 || row >= m_rows.size())
        return;
    const std::size_t i = std::size_t(m_rows.at(row));
    if (!m_items[i].hasChildren)
        return;
    m_expanded[i] = !m_expanded[i];
    rebuild();
}

void OutlineModel::rebuild()
{
    beginResetModel();
    m_rows.clear();
    // An entry is visible when every ancestor is expanded. Walking in order, track the
    // depth below which entries are hidden.
    int hiddenBelow = -1;
    for (std::size_t i = 0; i < m_items.size(); ++i) {
        const int depth = m_items[i].depth;
        if (hiddenBelow >= 0 && depth > hiddenBelow)
            continue;
        hiddenBelow = -1;
        m_rows.append(int(i));
        if (m_items[i].hasChildren && !m_expanded[i])
            hiddenBelow = depth;
    }
    endResetModel();
}
