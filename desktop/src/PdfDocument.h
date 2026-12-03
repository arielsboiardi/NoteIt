// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "OutlineModel.h"
#include "SearchModel.h"

#include <QObject>
#include <QColor>
#include <QHash>
#include <QPointF>
#include <QRectF>
#include <QSizeF>
#include <QTimer>
#include <QUrl>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

#include <memory>

class MuDocument;
class LinkPreviewer;

/// A PDF opened for QML. Pages are drawn by the "pages" image provider:
/// `image://pages/<docId>/<page index>`.
class PdfDocument : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QUrl source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(Status status READ status NOTIFY statusChanged)
    Q_PROPERTY(QString errorString READ errorString NOTIFY statusChanged)
    Q_PROPERTY(int docId READ docId NOTIFY statusChanged)
    Q_PROPERTY(int pageCount READ pageCount NOTIFY statusChanged)
    Q_PROPERTY(qreal maxPageWidth READ maxPageWidth NOTIFY statusChanged)
    Q_PROPERTY(QString title READ title NOTIFY statusChanged)
    Q_PROPERTY(QString fileName READ fileName NOTIFY sourceChanged)
    Q_PROPERTY(QString filePath READ filePath NOTIFY sourceChanged)
    Q_PROPERTY(OutlineModel *outline READ outline CONSTANT)
    Q_PROPERTY(SearchModel *search READ search CONSTANT)

    // Annotations (see "Annotations" below)
    Q_PROPERTY(bool canAnnotate READ canAnnotate NOTIFY statusChanged)
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)
    Q_PROPERTY(bool canUndo READ canUndo NOTIFY historyChanged)
    Q_PROPERTY(bool canRedo READ canRedo NOTIFY historyChanged)
    Q_PROPERTY(QString undoName READ undoName NOTIFY historyChanged)
    Q_PROPERTY(QString redoName READ redoName NOTIFY historyChanged)
    Q_PROPERTY(bool modified READ isModified NOTIFY historyChanged)

public:
    enum Status { Null, Ready, NeedsPassword, Error };
    Q_ENUM(Status)

    explicit PdfDocument(QObject *parent = nullptr);
    ~PdfDocument() override;

    QUrl source() const { return m_source; }
    void setSource(const QUrl &source);

    Status status() const { return m_status; }
    QString errorString() const { return m_error; }
    int docId() const { return m_docId; }
    int pageCount() const;
    qreal maxPageWidth() const;
    /// The document's title, or its file name when it has none.
    QString title() const;
    /// The file name without its extension.
    QString fileName() const;
    QString filePath() const { return m_source.toLocalFile(); }
    OutlineModel *outline() { return &m_outline; }
    SearchModel *search() { return &m_search; }

    /// Page size in points.
    Q_INVOKABLE QSizeF pageSize(int index) const;
    /// Unlocks a password-protected document. Returns false for a wrong password.
    Q_INVOKABLE bool unlock(const QString &password);

    /// The page's links: { x, y, width, height, uri, page, targetY } with page -1 for
    /// links out of the document and targetY -1 when the link names no point.
    Q_INVOKABLE QVariantList links(int page) const;
    /// What to show when hovering link `link` of `page`: { caption, uri } for web links;
    /// { caption, page, x, y, width, height (the region in points), displayWidth,
    /// displayHeight } for the rest. Empty if there's nothing to show.
    Q_INVOKABLE QVariantMap linkPreview(int page, int link);

    /// File and PDF properties for Document Info: a list of sections { title, rows }, each
    /// row { label, value }. Rows without a value are left out.
    Q_INVOKABLE QVariantList info() const;

    // ---- Annotations ----
    //
    // Pages and annotations use points from the page's top-left corner. Annotations are
    // identified by `id` within their page. Every change can be undone, and is saved to
    // the file shortly after (and when the document closes).

    bool canAnnotate() const;
    /// Changes whenever a page's drawing changes. Page images add
    /// pageRevision(page) to their URL, which bindings re-read when this changes.
    int revision() const { return m_revision; }
    Q_INVOKABLE QString pageRevision(int page) const;

    /// The page's annotations, in drawing order: { id, kind ("highlight", "underline",
    /// "strikeout", "note", "ink", "area" or "other"), subtype (the PDF's name),
    /// x, y, width, height, lines: [rect], strokes: [[point]], color, lineWidth,
    /// contents, modified (a date, or undefined) }.
    Q_INVOKABLE QVariantList annotations(int page) const;

    /// Each returns the new annotation's id, or 0 if nothing was made. `kind` is
    /// "highlight", "underline" or "strikeout"; `lines` are rectangles, one per line.
    Q_INVOKABLE int addMarkup(int page, const QString &kind, const QVariantList &lines, const QColor &color);
    Q_INVOKABLE int addNote(int page, QPointF centre, const QColor &color, const QString &text = {});
    /// `strokes`: a list of lists of points.
    Q_INVOKABLE int addInk(int page, const QVariantList &strokes, const QColor &color, qreal lineWidth);
    Q_INVOKABLE int addArea(int page, QRectF rect, const QColor &color, qreal lineWidth);

    Q_INVOKABLE bool setAnnotationColor(int page, int id, const QColor &color);
    Q_INVOKABLE bool setAnnotationLineWidth(int page, int id, qreal lineWidth);
    Q_INVOKABLE bool setAnnotationContents(int page, int id, const QString &text);
    Q_INVOKABLE bool moveAnnotation(int page, int id, qreal dx, qreal dy);
    Q_INVOKABLE bool setAreaRect(int page, int id, QRectF rect);
    /// Changes the text that markup covers: `lines` as markupLines() gives them.
    Q_INVOKABLE bool setMarkupLines(int page, int id, const QVariantList &lines);
    /// Leaves an annotation out of the page's drawing, e.g. while a preview stands in for
    /// it during a drag. Within beginChanges(), so it is never saved hidden.
    Q_INVOKABLE bool setAnnotationHidden(int page, int id, bool hidden);
    Q_INVOKABLE bool removeAnnotation(int page, int id);

    /// The text between `from` and `to` on `page` (in reading order), as markup lines:
    /// one rectangle per line. Empty when there's no text between them.
    Q_INVOKABLE QVariantList markupLines(int page, QPointF from, QPointF to) const;
    /// Where the page's text starts and ends across the page: { left, right } in points.
    Q_INVOKABLE QVariantMap textEdges(int page) const;

    /// Text rectangles joined into one per line, trimmed so lines don't overlap.
    static QList<QRectF> joinLines(QList<QRectF> rects);

    /// Changes between these two calls undo as one step called `name` (a drag, say).
    Q_INVOKABLE void beginChanges(const QString &name);
    Q_INVOKABLE void endChanges();

    bool canUndo() const;
    bool canRedo() const;
    QString undoName() const;
    QString redoName() const;
    bool isModified() const;
    Q_INVOKABLE bool undo();
    Q_INVOKABLE bool redo();
    /// Saves now (it happens on its own shortly after each change). Returns false and
    /// emits saveFailed if the file can't be written.
    Q_INVOKABLE bool save();

    /// The engine document, once it is ready (for C++ helpers like TextSelection).
    std::shared_ptr<MuDocument> engine() const { return m_status == Ready ? m_doc : nullptr; }

signals:
    void sourceChanged();
    void statusChanged();
    /// Pages were drawn differently: `page`, or every page when -1.
    void pagesChanged(int page);
    void revisionChanged();
    /// `page`'s annotations changed, or every page's when -1.
    void annotationsChanged(int page);
    void historyChanged();
    void saveFailed(const QString &error);

private:
    void close();
    void setStatus(Status status, const QString &error = {});
    /// After an edit of `page` (-1: any page) that succeeded.
    void edited(int page);

    QUrl m_source;
    Status m_status = Null;
    QString m_error;
    int m_docId = 0;
    std::shared_ptr<MuDocument> m_doc;
    OutlineModel m_outline;
    SearchModel m_search;
    std::unique_ptr<LinkPreviewer> m_previewer;
    int m_revision = 0;
    int m_openChanges = 0;
    QTimer m_autosave;
    mutable QHash<int, QVariantMap> m_textEdges;
};
