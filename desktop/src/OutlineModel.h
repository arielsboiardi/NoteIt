// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "engine/MuDocument.h"

#include <QAbstractListModel>
#include <QtQml/qqmlregistration.h>

/// The table of contents as an expandable tree, flattened to the rows currently visible.
/// Everything starts collapsed.
class OutlineModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("Provided by PdfDocument")

    Q_PROPERTY(bool isEmpty READ isEmpty NOTIFY reset)

public:
    enum Role { TitleRole = Qt::UserRole + 1, PageRole, YRole, DepthRole, HasChildrenRole, ExpandedRole };

    explicit OutlineModel(QObject *parent = nullptr);

    void setItems(std::vector<MuDocument::OutlineItem> items);
    bool isEmpty() const { return m_items.empty(); }

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    /// Expands or collapses the entry on `row`.
    Q_INVOKABLE void toggle(int row);

signals:
    void reset();

private:
    void rebuild();

    std::vector<MuDocument::OutlineItem> m_items;
    std::vector<bool> m_expanded;
    QList<int> m_rows; ///< indices into m_items
};
