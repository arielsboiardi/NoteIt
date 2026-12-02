// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QImage>
#include <QList>
#include <QtNumeric>
#include <QMutex>
#include <QPointF>
#include <QRectF>
#include <QSizeF>
#include <QString>

#include <list>
#include <map>
#include <memory>
#include <utility>
#include <vector>

struct fz_context;
struct fz_document;
struct fz_display_list;
struct fz_outline;

/// Owns MuPDF's root context. Every thread gets its own clone of it, which is what
/// MuPDF requires for multithreaded use.
namespace MuContext {
fz_context *forThisThread();
}

/// One open document. All MuPDF calls go through here and are wrapped in fz_try, so a
/// MuPDF error never unwinds through C++ code.
///
/// Thread-safe: the document is only touched under `m_mutex`; rendering a page from its
/// cached display list happens outside the lock, so several pages render in parallel.
class MuDocument
{
public:
    static std::shared_ptr<MuDocument> open(const QString &path, QString *error);
    ~MuDocument();

    MuDocument(const MuDocument &) = delete;
    MuDocument &operator=(const MuDocument &) = delete;

    bool needsPassword() const;
    /// Unlocks an encrypted document. Returns false for a wrong password.
    bool authenticate(const QString &password);

    int pageCount() const;
    /// Page size in PDF points (1/72 inch), with the page's rotation applied.
    QSizeF pageSize(int index) const;
    /// The widest page, in points.
    qreal maxPageWidth() const { return m_maxPageWidth; }
    QString title() const;
    /// A metadata entry, by MuPDF's key: "format" ("PDF 1.7"), "encryption", "info:Title",
    /// "info:Author", "info:CreationDate"… Empty when missing.
    QString metadata(const char *key) const;

    /// Renders a page at `scale` pixels per point. Returns a null image on failure.
    QImage render(int index, double scale, QString *error) const;

    // ---- Text ------------------------------------------------------------------
    // Points are in page coordinates: points from the page's top-left corner.

    enum class Snap { Characters, Words, Lines };

    /// Whether there is text at `point` (within `tolerance` points).
    bool hasTextAt(int index, QPointF point, qreal tolerance = 2) const;
    /// The text between `a` and `b` in reading order, as one rectangle per run of
    /// characters on a line.
    QList<QRectF> selectionRects(int index, QPointF a, QPointF b) const;
    QString selectionText(int index, QPointF a, QPointF b) const;
    /// Widens the selection between `a` and `b` to whole words or lines.
    void snapSelection(int index, QPointF *a, QPointF *b, Snap snap) const;

    // ---- Outline and search ----------------------------------------------------

    struct OutlineItem
    {
        QString title;
        int page = -1;   ///< -1 when the entry points outside the document
        qreal y = -1;    ///< target in page points from the top, or -1 for the page top
        int depth = 0;
        bool hasChildren = false;
    };
    /// The table of contents in display order (parents before their children).
    std::vector<OutlineItem> outline() const;

    struct SearchHit
    {
        QList<QRectF> rects;  ///< one per line the match covers
        QString context;      ///< the line the match is on
        int matchStart = -1;  ///< where the match is in `context`, -1 if unknown
        int matchLength = 0;
    };
    /// Case-insensitive search of one page.
    QList<SearchHit> search(int index, const QString &needle) const;

    // ---- Links and text lines -------------------------------------------------

    struct Link
    {
        QRectF rect;         ///< on the link's page
        QString uri;         ///< set for links out of the document (web, mail…)
        int page = -1;       ///< target page for links within the document
        qreal x = qQNaN();   ///< target point on that page; NaN where the link leaves it open
        qreal y = qQNaN();
    };
    QList<Link> links(int index) const;

    struct TextLine
    {
        QString text;
        QRectF bounds;
    };
    /// The page's text, line by line (a line may be part of a visual line).
    QList<TextLine> textLines(int index) const;
    /// The text inside `rect`.
    QString textInRect(int index, QRectF rect) const;

private:
    MuDocument() = default;
    /// Reads the page count and sizes. Called once the document is unlocked.
    bool loadLayout(QString *error);
    /// A kept reference to the page's display list (created and cached on first use),
    /// or nullptr on failure. The caller drops it.
    fz_display_list *keepDisplayList(fz_context *ctx, int index, QString *error) const;
    /// The page's structured text (an fz_stext_page), created and cached on first use.
    /// Call with `m_textMutex` held; the result stays valid until the mutex is released.
    void *textPage(fz_context *ctx, int index) const;
    QPointF origin(int index) const;

    fz_document *m_doc = nullptr;
    std::vector<QSizeF> m_sizes;
    /// Top-left corner of each page's bounds in MuPDF's page space (usually 0, 0).
    std::vector<QPointF> m_origins;
    qreal m_maxPageWidth = 0;
    bool m_locked = false;

    mutable QMutex m_mutex;
    /// Most recently used first.
    mutable std::list<std::pair<int, fz_display_list *>> m_lists;
    static constexpr std::size_t kMaxCachedLists = 48;

    /// Structured text pages (fz_stext_page, which MuPDF declares as an anonymous struct,
    /// so it can't be named here). They are not reference counted, so all
    /// use of them happens under this lock. Lock order: m_textMutex before m_mutex.
    mutable QMutex m_textMutex;
    mutable std::list<std::pair<int, void *>> m_texts;

    /// Links per page, read on first use. Guarded by m_mutex.
    mutable std::map<int, QList<Link>> m_links;
    static constexpr std::size_t kMaxCachedTexts = 24;
};
