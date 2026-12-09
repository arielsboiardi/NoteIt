// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "MuDocument.h"

#include <QByteArray>
#include <QColor>
#include <QList>
#include <QPointF>
#include <QString>

/// File ▸ Export Annotations: the document's annotations written out, as a Markdown list
/// or as a proof: a PDF in which each page sits, unchanged, on a wider page and every
/// annotation is written out in the margin beside it, numbered and tied to its mark by a
/// leader line. Proofreading marks read as instructions ("Replace “teh” → “the”").
///
/// As the Apple app does it (AnnotationExport.swift there): the same entries, numbers,
/// Markdown and layout, so the two apps export a document alike. Both outputs number the
/// annotations through the whole document. The document itself is only read.
namespace AnnotationExport {

enum class Kind { Replace, Delete, Insert, Highlight, Underline, Squiggly, Note, TextBox, Drawing, Line, Area, Oval };

/// "Replace", "Text box"…
QString title(Kind kind);

/// One annotation as exported.
struct Entry
{
    int number = 0;      ///< from 1, through the whole document
    int page = 0;
    Kind kind = Kind::Note;
    QColor color;
    QString marked;      ///< the text marked: for a Replace or Delete, the text to go
    QString text;        ///< a Replace's or Insert's new text; a text box's text
    QString before;      ///< an Insert: the word before it, if any
    QString after;       ///< and the word after it
    QString comment;     ///< the annotation's note (a Replace's: its strikeout's)
    QPointF anchor;      ///< where the number goes beside the mark, in page points
    /// Where the mark is, for putting the marks in reading order: the middle of its
    /// (first) line of text, at its left; for a caret, its point.
    QPointF place;
};

/// The annotations worth writing out, page by page, top to bottom: everything the
/// sidebar lists but drawings and shapes with no note, and empty notes.
QList<Entry> entries(const MuDocument &document);

/// The annotations as Markdown: a heading per page, then a list numbered as the margin
/// notes are.
QString markdown(const MuDocument &document, const QString &title);
QString markdown(const QList<Entry> &entries, const MuDocument &document, const QString &title);
/// The user's text with what Markdown would read as formatting escaped.
QString escaped(const QString &text);

/// The proof's layout, in points.
namespace Layout {
/// The margin added to the right of a page: 60% of its width, at least 3 inches.
qreal marginWidth(qreal pageWidth);
}

/// The proof as a PDF: each page of `document` (or of `pages`, 0-based, for printing
/// some) on a page wider by Layout::marginWidth, its annotations written out in that
/// margin, numbered as in the whole document. Notes that don't fit beside their page go
/// on a page of their own right after it. Empty, with `error` set, on failure.
QByteArray marginPdf(const MuDocument &document, QString *error, const QList<int> &pages = {});

}
