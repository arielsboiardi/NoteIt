// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QHash>
#include <QObject>
#include <QPointF>
#include <QPointer>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

#include "PdfDocument.h"

/// The text selection in one document, possibly spanning several pages.
///
/// It runs from an anchor (where the drag started) to a focus (where the pointer is).
/// With word or line granularity both ends snap outwards to whole words or lines.
/// Coordinates are page points from the page's top-left corner.
class TextSelection : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(PdfDocument *document READ document WRITE setDocument NOTIFY documentChanged)
    Q_PROPERTY(bool hasSelection READ hasSelection NOTIFY changed)
    /// Bumped on every change, for QML bindings that call rectsOnPage().
    Q_PROPERTY(int revision READ revision NOTIFY changed)

public:
    enum Granularity { Characters, Words, Lines };
    Q_ENUM(Granularity)

    explicit TextSelection(QObject *parent = nullptr);

    PdfDocument *document() const { return m_document; }
    void setDocument(PdfDocument *document);

    bool hasSelection() const;
    int revision() const { return m_revision; }

    Q_INVOKABLE bool hasTextAt(int page, qreal x, qreal y) const;

    Q_INVOKABLE void start(int page, qreal x, qreal y, Granularity granularity = Characters);
    Q_INVOKABLE void extend(int page, qreal x, qreal y);
    Q_INVOKABLE void selectAll();
    Q_INVOKABLE void clear();

    /// The selected text's rectangles on `page`, in page points (a list of rect).
    Q_INVOKABLE QVariantList rectsOnPage(int page) const;
    Q_INVOKABLE QString text() const;
    Q_INVOKABLE void copy() const;
    /// Marks the selected text with a "highlight", "underline" or "strikeout" annotation
    /// (one per page, one rectangle per line), as one undo step, and clears the
    /// selection. Returns false if nothing was marked.
    Q_INVOKABLE bool markup(const QString &kind, const QColor &color, qreal opacity = 1);
    /// Replace Text: strikes the selected text out, with a caret at its end for the new
    /// text, as one undo step, and clears the selection. Returns the caret: { page, id },
    /// or null if nothing was marked.
    Q_INVOKABLE QVariant replaceText(const QColor &color, qreal opacity = 1);

signals:
    void documentChanged();
    void changed();

private:
    struct End
    {
        int page = -1;
        /// For characters both points are the same; for words and lines they are the
        /// start and end of the word or line under the pointer.
        QPointF from;
        QPointF to;
    };

    End makeEnd(int page, QPointF point) const;
    /// The selection as (first page, start point) .. (last page, end point).
    bool range(int *firstPage, QPointF *start, int *lastPage, QPointF *end) const;
    /// The selected span on `page`, given the range.
    bool spanOnPage(int page, QPointF *a, QPointF *b) const;
    void notify();

    QPointer<PdfDocument> m_document;
    Granularity m_granularity = Characters;
    End m_anchor;
    End m_focus;
    bool m_active = false;
    int m_revision = 0;
    mutable QHash<int, QVariantList> m_rectCache;
};
