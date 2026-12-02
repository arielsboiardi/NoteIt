// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "OutlineModel.h"
#include "SearchModel.h"

#include <QObject>
#include <QSizeF>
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

    /// The engine document, once it is ready (for C++ helpers like TextSelection).
    std::shared_ptr<MuDocument> engine() const { return m_status == Ready ? m_doc : nullptr; }

signals:
    void sourceChanged();
    void statusChanged();

private:
    void close();
    void setStatus(Status status, const QString &error = {});

    QUrl m_source;
    Status m_status = Null;
    QString m_error;
    int m_docId = 0;
    std::shared_ptr<MuDocument> m_doc;
    OutlineModel m_outline;
    SearchModel m_search;
    std::unique_ptr<LinkPreviewer> m_previewer;
};
