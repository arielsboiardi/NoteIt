// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "engine/MuDocument.h"

#include <QHash>
#include <QRectF>
#include <QSizeF>
#include <QString>

#include <memory>
#include <optional>

/// Works out what to show when hovering a link: the counterpart of LinkPreviewer.swift.
///
/// The preview always shows the link's own target: a point on a page, or a page.
///
/// One refinement: many publishers' PDFs link citations to the page that holds the
/// reference, with no position on it. When the target page is a numbered list and the
/// link text is a number ("12"), the preview zooms to that entry on the target page. It
/// never looks at other pages, so "Fig. 5" (targeting the figure's page) is never
/// mistaken for reference 5.
class LinkPreviewer
{
public:
    struct Preview
    {
        QString uri;      ///< set for web links, which show only the address
        int page = -1;    ///< the page to show a region of
        QRectF region;    ///< in page points
        QSizeF size;      ///< on screen, in points
        QString caption;
    };

    explicit LinkPreviewer(std::shared_ptr<MuDocument> document) : m_document(std::move(document)) {}

    std::optional<Preview> preview(int page, const MuDocument::Link &link);

private:
    QRectF regionAround(QPointF point, int page);
    QRectF textArea(int page);
    std::optional<int> citationNumber(int page, const MuDocument::Link &link) const;
    std::optional<QRectF> listEntry(int number, int page);
    const QList<MuDocument::TextLine> &pieces(int page);
    std::optional<Preview> render(int page, QRectF region, const QString &caption, qreal maxWidth = 0) const;

    std::shared_ptr<MuDocument> m_document;
    QHash<int, QList<MuDocument::TextLine>> m_pieces;
    QHash<int, QRectF> m_textAreas;
};
