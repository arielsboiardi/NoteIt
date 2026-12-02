// SPDX-License-Identifier: GPL-3.0-or-later
#include "MuDocument.h"

extern "C" {
#include <mupdf/fitz.h>
#include <mupdf/pdf.h>
}

#include <QFile>
#include <QMutexLocker>
#include <QSaveFile>

#include <cmath>

#include <algorithm>
#include <mutex>

// Rules for the fz_try blocks below: only C calls inside fz_try/fz_always (a MuPDF error
// longjmps out of them, skipping C++ destructors), never `return` from fz_try or fz_always,
// and mark variables assigned inside fz_try with fz_var.

namespace {

// Never destroyed, like the root context: worker threads (thread pools, the image
// loader) may still finish a render, or drop their context, while the program exits,
// after static objects are gone.
std::mutex *const g_locks = new std::mutex[FZ_LOCK_MAX];

void lockFn(void *, int lock) { g_locks[lock].lock(); }
void unlockFn(void *, int lock) { g_locks[lock].unlock(); }

fz_context *rootContext()
{
    // Created once and kept for the life of the process: the per-thread clones depend on it.
    static fz_context *root = [] {
        static fz_locks_context locks{nullptr, lockFn, unlockFn};
        fz_context *ctx = fz_new_context(nullptr, &locks, FZ_STORE_DEFAULT);
        if (ctx)
            fz_register_document_handlers(ctx);
        return ctx;
    }();
    return root;
}

struct ThreadContext
{
    fz_context *ctx = nullptr;
    ~ThreadContext()
    {
        if (ctx)
            fz_drop_context(ctx);
    }
};

QString caught(fz_context *ctx)
{
    return QString::fromUtf8(fz_caught_message(ctx));
}

} // namespace

fz_context *MuContext::forThisThread()
{
    thread_local ThreadContext holder;
    if (!holder.ctx) {
        fz_context *root = rootContext();
        holder.ctx = root ? fz_clone_context(root) : nullptr;
    }
    return holder.ctx;
}

std::shared_ptr<MuDocument> MuDocument::open(const QString &path, QString *error)
{
    fz_context *ctx = MuContext::forThisThread();
    if (!ctx) {
        *error = QStringLiteral("Could not start the PDF engine.");
        return {};
    }

    const QByteArray utf8Path = path.toUtf8();
    fz_document *doc = nullptr;
    fz_buffer *buffer = nullptr;
    fz_stream *stream = nullptr;
    int needsPassword = 0;
    fz_var(doc);
    fz_var(buffer);
    fz_var(stream);
    fz_try(ctx)
    {
        // Read from memory, so the file isn't held open: saving replaces it, which
        // Windows refuses for an open file.
        buffer = fz_read_file(ctx, utf8Path.constData());
        stream = fz_open_buffer(ctx, buffer);
        doc = fz_open_document_with_stream(ctx, utf8Path.constData(), stream);
        needsPassword = fz_needs_password(ctx, doc);
        // Edits are recorded for undo; any PDF can be annotated.
        if (pdf_document *pdf = pdf_specifics(ctx, doc))
            pdf_enable_journal(ctx, pdf);
    }
    fz_always(ctx)
    {
        fz_drop_stream(ctx, stream);
        fz_drop_buffer(ctx, buffer);
    }
    fz_catch(ctx)
    {
        fz_drop_document(ctx, doc);
        *error = caught(ctx);
        return {};
    }

    std::shared_ptr<MuDocument> result(new MuDocument);
    result->m_doc = doc;
    result->m_locked = needsPassword != 0;
    if (!result->m_locked && !result->loadLayout(error))
        return {};
    return result;
}

MuDocument::~MuDocument()
{
    fz_context *ctx = MuContext::forThisThread();
    for (auto &entry : m_texts)
        fz_drop_stext_page(ctx, static_cast<fz_stext_page *>(entry.second));
    for (auto &entry : m_lists)
        fz_drop_display_list(ctx, entry.second);
    fz_drop_document(ctx, m_doc);
}

bool MuDocument::needsPassword() const
{
    QMutexLocker lock(&m_mutex);
    return m_locked;
}

bool MuDocument::authenticate(const QString &password)
{
    QMutexLocker lock(&m_mutex);
    if (!m_locked)
        return true;

    fz_context *ctx = MuContext::forThisThread();
    const QByteArray utf8 = password.toUtf8();
    int ok = 0;
    fz_try(ctx)
        ok = fz_authenticate_password(ctx, m_doc, utf8.constData());
    fz_catch(ctx)
        ok = 0;
    if (!ok)
        return false;

    m_locked = false;
    QString ignored;
    lock.unlock();
    return loadLayout(&ignored);
}

bool MuDocument::loadLayout(QString *error)
{
    QMutexLocker lock(&m_mutex);
    fz_context *ctx = MuContext::forThisThread();

    int count = 0;
    fz_try(ctx)
        count = fz_count_pages(ctx, m_doc);
    fz_catch(ctx)
    {
        *error = caught(ctx);
        return false;
    }

    std::vector<QSizeF> sizes(std::size_t(std::max(count, 0)));
    std::vector<QPointF> origins(sizes.size());
    for (int i = 0; i < count; ++i) {
        fz_page *page = nullptr;
        fz_rect bounds = fz_empty_rect;
        fz_var(page);
        fz_try(ctx)
        {
            page = fz_load_page(ctx, m_doc, i);
            bounds = fz_bound_page(ctx, page);
        }
        fz_always(ctx)
            fz_drop_page(ctx, page);
        fz_catch(ctx)
        {
            // A broken page still gets a slot, at Letter size, so the rest stay reachable.
            bounds = fz_make_rect(0, 0, 612, 792);
        }
        sizes[std::size_t(i)] = QSizeF(bounds.x1 - bounds.x0, bounds.y1 - bounds.y0);
        origins[std::size_t(i)] = QPointF(bounds.x0, bounds.y0);
    }

    m_sizes = std::move(sizes);
    m_origins = std::move(origins);
    m_maxPageWidth = 0;
    for (const QSizeF &size : m_sizes)
        m_maxPageWidth = std::max(m_maxPageWidth, size.width());
    return true;
}

int MuDocument::pageCount() const
{
    QMutexLocker lock(&m_mutex);
    return int(m_sizes.size());
}

QSizeF MuDocument::pageSize(int index) const
{
    QMutexLocker lock(&m_mutex);
    if (index < 0 || std::size_t(index) >= m_sizes.size())
        return {};
    return m_sizes[std::size_t(index)];
}

QString MuDocument::title() const
{
    QMutexLocker lock(&m_mutex);
    fz_context *ctx = MuContext::forThisThread();
    char buffer[512] = {};
    int length = -1;
    fz_try(ctx)
        length = fz_lookup_metadata(ctx, m_doc, FZ_META_INFO_TITLE, buffer, int(sizeof buffer));
    fz_catch(ctx)
        length = -1;
    return length > 0 ? QString::fromUtf8(buffer).trimmed() : QString();
}

fz_display_list *MuDocument::keepDisplayList(fz_context *ctx, int index, QString *error) const
{
    QMutexLocker lock(&m_mutex);
    if (m_locked || index < 0 || std::size_t(index) >= m_sizes.size()) {
        *error = QStringLiteral("No such page.");
        return nullptr;
    }

    for (auto it = m_lists.begin(); it != m_lists.end(); ++it) {
        if (it->first == index) {
            m_lists.splice(m_lists.begin(), m_lists, it);
            return fz_keep_display_list(ctx, it->second);
        }
    }

    fz_page *page = nullptr;
    fz_display_list *list = nullptr;
    fz_var(page);
    fz_var(list);
    fz_try(ctx)
    {
        page = fz_load_page(ctx, m_doc, index);
        list = fz_new_display_list_from_page(ctx, page);
    }
    fz_always(ctx)
        fz_drop_page(ctx, page);
    fz_catch(ctx)
    {
        *error = caught(ctx);
        return nullptr;
    }

    m_lists.emplace_front(index, list);
    while (m_lists.size() > kMaxCachedLists) {
        fz_drop_display_list(ctx, m_lists.back().second);
        m_lists.pop_back();
    }
    return fz_keep_display_list(ctx, list);
}

QImage MuDocument::render(int index, double scale, QString *error) const
{
    fz_context *ctx = MuContext::forThisThread();
    if (!ctx) {
        *error = QStringLiteral("Could not start the PDF engine.");
        return {};
    }

    fz_display_list *list = keepDisplayList(ctx, index, error);
    if (!list)
        return {};

    fz_pixmap *pixmap = nullptr;
    fz_var(pixmap);
    fz_try(ctx)
    {
        // No alpha: MuPDF clears the pixmap to white, the colour of paper.
        pixmap = fz_new_pixmap_from_display_list(ctx, list, fz_scale(float(scale), float(scale)),
                                                 fz_device_rgb(ctx), 0);
    }
    fz_always(ctx)
        fz_drop_display_list(ctx, list);
    fz_catch(ctx)
    {
        *error = caught(ctx);
        return {};
    }

    const QImage view(fz_pixmap_samples(ctx, pixmap), fz_pixmap_width(ctx, pixmap),
                      fz_pixmap_height(ctx, pixmap), int(fz_pixmap_stride(ctx, pixmap)),
                      QImage::Format_RGB888);
    QImage image = view.copy();
    fz_drop_pixmap(ctx, pixmap);
    return image;
}

// ---- Text --------------------------------------------------------------------

namespace {

fz_point toFz(QPointF point, QPointF origin)
{
    return fz_make_point(float(point.x() + origin.x()), float(point.y() + origin.y()));
}

QPointF fromFz(fz_point point, QPointF origin)
{
    return QPointF(point.x - origin.x(), point.y - origin.y());
}

} // namespace

QPointF MuDocument::origin(int index) const
{
    QMutexLocker lock(&m_mutex);
    return index >= 0 && std::size_t(index) < m_origins.size() ? m_origins[std::size_t(index)] : QPointF();
}

void *MuDocument::textPage(fz_context *ctx, int index) const
{
    for (auto it = m_texts.begin(); it != m_texts.end(); ++it) {
        if (it->first == index) {
            m_texts.splice(m_texts.begin(), m_texts, it);
            return it->second;
        }
    }

    QString error;
    fz_display_list *list = keepDisplayList(ctx, index, &error);
    if (!list)
        return nullptr;

    fz_stext_page *text = nullptr;
    fz_var(text);
    fz_try(ctx)
    {
        fz_stext_options options;
        fz_init_stext_options(ctx, &options);
        text = fz_new_stext_page_from_display_list(ctx, list, &options);
    }
    fz_always(ctx)
    {
        fz_drop_display_list(ctx, list);
    }
    fz_catch(ctx)
    {
        return nullptr;
    }

    m_texts.emplace_front(index, text);
    while (m_texts.size() > kMaxCachedTexts) {
        fz_drop_stext_page(ctx, static_cast<fz_stext_page *>(m_texts.back().second));
        m_texts.pop_back();
    }
    return text;
}

bool MuDocument::hasTextAt(int index, QPointF point, qreal tolerance) const
{
    QMutexLocker lock(&m_textMutex);
    fz_context *ctx = MuContext::forThisThread();
    auto *text = static_cast<fz_stext_page *>(textPage(ctx, index));
    if (!text)
        return false;

    const fz_point p = toFz(point, origin(index));
    const float t = float(tolerance);
    for (fz_stext_block *block = text->first_block; block; block = block->next) {
        if (block->type != FZ_STEXT_BLOCK_TEXT)
            continue;
        for (fz_stext_line *line = block->u.t.first_line; line; line = line->next) {
            const fz_rect r = line->bbox;
            if (p.x >= r.x0 - t && p.x <= r.x1 + t && p.y >= r.y0 - t && p.y <= r.y1 + t)
                return true;
        }
    }
    return false;
}

QList<QRectF> MuDocument::selectionRects(int index, QPointF a, QPointF b) const
{
    QMutexLocker lock(&m_textMutex);
    fz_context *ctx = MuContext::forThisThread();
    auto *text = static_cast<fz_stext_page *>(textPage(ctx, index));
    if (!text)
        return {};

    const QPointF o = origin(index);
    std::vector<fz_quad> quads(512);
    int count = 0;
    for (;;) {
        fz_try(ctx)
        {
            count = fz_highlight_selection(ctx, text, toFz(a, o), toFz(b, o), quads.data(), int(quads.size()));
        }
        fz_catch(ctx)
        {
            count = 0;
        }
        if (count < int(quads.size()) || quads.size() >= 65536)
            break;
        quads.resize(quads.size() * 4);
    }

    QList<QRectF> rects;
    rects.reserve(count);
    for (int i = 0; i < count; ++i) {
        const fz_rect r = fz_rect_from_quad(quads[std::size_t(i)]);
        rects.append(QRectF(fromFz(fz_make_point(r.x0, r.y0), o), fromFz(fz_make_point(r.x1, r.y1), o)));
    }
    return rects;
}

QString MuDocument::selectionText(int index, QPointF a, QPointF b) const
{
    QMutexLocker lock(&m_textMutex);
    fz_context *ctx = MuContext::forThisThread();
    auto *text = static_cast<fz_stext_page *>(textPage(ctx, index));
    if (!text)
        return {};

    const QPointF o = origin(index);
    char *copied = nullptr;
    fz_var(copied);
    fz_try(ctx)
    {
        copied = fz_copy_selection(ctx, text, toFz(a, o), toFz(b, o), 0);
    }
    fz_catch(ctx)
    {
        copied = nullptr;
    }
    const QString result = copied ? QString::fromUtf8(copied) : QString();
    fz_free(ctx, copied);
    return result;
}

void MuDocument::snapSelection(int index, QPointF *a, QPointF *b, Snap snap) const
{
    if (snap == Snap::Characters)
        return;

    QMutexLocker lock(&m_textMutex);
    fz_context *ctx = MuContext::forThisThread();
    auto *text = static_cast<fz_stext_page *>(textPage(ctx, index));
    if (!text)
        return;

    const QPointF o = origin(index);
    fz_point pa = toFz(*a, o);
    fz_point pb = toFz(*b, o);
    const int mode = snap == Snap::Words ? FZ_SELECT_WORDS : FZ_SELECT_LINES;
    bool ok = true;
    fz_try(ctx)
    {
        fz_snap_selection(ctx, text, &pa, &pb, mode);
    }
    fz_catch(ctx)
    {
        ok = false;
    }
    if (ok) {
        *a = fromFz(pa, o);
        *b = fromFz(pb, o);
    }
}

// ---- Outline and search ---------------------------------------------------------

namespace {

void walkOutline(fz_context *ctx, fz_document *doc, fz_outline *node, int depth,
                 const std::vector<QPointF> &origins, std::vector<MuDocument::OutlineItem> &out)
{
    for (; node; node = node->next) {
        int page = -1;
        fz_try(ctx)
        {
            page = node->page.page >= 0 ? fz_page_number_from_location(ctx, doc, node->page) : -1;
        }
        fz_catch(ctx)
        {
            page = -1;
        }
        MuDocument::OutlineItem item;
        item.title = QString::fromUtf8(node->title ? node->title : "").simplified();
        item.page = page;
        if (page >= 0 && std::size_t(page) < origins.size() && node->y > 0)
            item.y = node->y - origins[std::size_t(page)].y();
        item.depth = depth;
        item.hasChildren = node->down != nullptr;
        out.push_back(item);
        walkOutline(ctx, doc, node->down, depth + 1, origins, out);
    }
}

QString lineText(fz_stext_line *line)
{
    QString text;
    for (fz_stext_char *ch = line->first_char; ch; ch = ch->next)
        text.append(QString::fromUcs4(reinterpret_cast<const char32_t *>(&ch->c), 1));
    return text;
}

} // namespace

std::vector<MuDocument::OutlineItem> MuDocument::outline() const
{
    QMutexLocker lock(&m_mutex);
    std::vector<OutlineItem> items;
    if (m_locked)
        return items;

    fz_context *ctx = MuContext::forThisThread();
    fz_outline *root = nullptr;
    fz_var(root);
    fz_try(ctx)
    {
        root = fz_load_outline(ctx, m_doc);
    }
    fz_catch(ctx)
    {
        return items;
    }
    walkOutline(ctx, m_doc, root, 0, m_origins, items);
    fz_drop_outline(ctx, root);
    return items;
}

QList<MuDocument::SearchHit> MuDocument::search(int index, const QString &needle) const
{
    QMutexLocker lock(&m_mutex);
    QList<SearchHit> hits;
    if (m_locked || needle.isEmpty() || index < 0 || std::size_t(index) >= m_sizes.size())
        return hits;

    fz_context *ctx = MuContext::forThisThread();
    const QByteArray utf8 = needle.toUtf8();
    const QPointF o = m_origins[std::size_t(index)];
    constexpr int kMaxQuads = 1024;
    std::vector<fz_quad> quads(kMaxQuads);
    std::vector<int> marks(kMaxQuads);

    // Not cached: searching walks every page once, which would only churn the cache.
    fz_page *page = nullptr;
    fz_stext_page *text = nullptr;
    int count = 0;
    fz_var(page);
    fz_var(text);
    fz_try(ctx)
    {
        page = fz_load_page(ctx, m_doc, index);
        fz_stext_options options;
        fz_init_stext_options(ctx, &options);
        text = fz_new_stext_page_from_page(ctx, page, &options);
        count = fz_search_stext_page(ctx, text, utf8.constData(), marks.data(), quads.data(), kMaxQuads);
    }
    fz_always(ctx)
    {
        fz_drop_page(ctx, page);
    }
    fz_catch(ctx)
    {
        fz_drop_stext_page(ctx, text);
        return hits;
    }

    for (int i = 0; i < count; ++i) {
        const fz_rect r = fz_rect_from_quad(quads[std::size_t(i)]);
        const QRectF rect(r.x0 - o.x(), r.y0 - o.y(), r.x1 - r.x0, r.y1 - r.y0);
        if (marks[std::size_t(i)] || hits.isEmpty())
            hits.append(SearchHit{});
        hits.last().rects.append(rect);
    }

    // Context: the text of the line each match starts on.
    for (SearchHit &hit : hits) {
        const QPointF centre = hit.rects.first().center() + o;
        for (fz_stext_block *block = text->first_block; block && hit.context.isEmpty(); block = block->next) {
            if (block->type != FZ_STEXT_BLOCK_TEXT)
                continue;
            for (fz_stext_line *line = block->u.t.first_line; line; line = line->next) {
                const fz_rect b = line->bbox;
                if (centre.x() >= b.x0 && centre.x() <= b.x1 && centre.y() >= b.y0 && centre.y() <= b.y1) {
                    hit.context = lineText(line).simplified();
                    break;
                }
            }
        }
        hit.matchStart = hit.context.indexOf(needle.simplified(), 0, Qt::CaseInsensitive);
        hit.matchLength = hit.matchStart >= 0 ? int(needle.simplified().size()) : 0;
    }

    fz_drop_stext_page(ctx, text);
    return hits;
}

// ---- Links and text lines -----------------------------------------------------

QList<MuDocument::Link> MuDocument::links(int index) const
{
    QMutexLocker lock(&m_mutex);
    if (m_locked || index < 0 || std::size_t(index) >= m_sizes.size())
        return {};
    if (auto found = m_links.find(index); found != m_links.end())
        return found->second;

    fz_context *ctx = MuContext::forThisThread();
    fz_page *page = nullptr;
    fz_link *first = nullptr;
    fz_var(page);
    fz_var(first);
    fz_try(ctx)
    {
        page = fz_load_page(ctx, m_doc, index);
        first = fz_load_links(ctx, page);
    }
    fz_catch(ctx)
    {
        fz_drop_link(ctx, first);
        fz_drop_page(ctx, page);
        return {};
    }

    const QPointF o = m_origins[std::size_t(index)];
    QList<Link> result;
    for (fz_link *link = first; link; link = link->next) {
        if (!link->uri)
            continue;
        Link item;
        item.rect = QRectF(link->rect.x0 - o.x(), link->rect.y0 - o.y(),
                           link->rect.x1 - link->rect.x0, link->rect.y1 - link->rect.y0);
        if (fz_is_external_link(ctx, link->uri)) {
            item.uri = QString::fromUtf8(link->uri);
            result.append(item);
            continue;
        }
        fz_link_dest dest = fz_make_link_dest_none();
        int target = -1;
        fz_try(ctx)
        {
            dest = fz_resolve_link_dest(ctx, m_doc, link->uri);
            target = dest.loc.page >= 0 ? fz_page_number_from_location(ctx, m_doc, dest.loc) : -1;
        }
        fz_catch(ctx)
        {
            target = -1;
        }
        if (target < 0 || std::size_t(target) >= m_sizes.size())
            continue;
        item.page = target;
        const QPointF to = m_origins[std::size_t(target)];
        const bool hasX = dest.type == FZ_LINK_DEST_XYZ || dest.type == FZ_LINK_DEST_FIT_R
                          || dest.type == FZ_LINK_DEST_FIT_V || dest.type == FZ_LINK_DEST_FIT_BV;
        const bool hasY = dest.type == FZ_LINK_DEST_XYZ || dest.type == FZ_LINK_DEST_FIT_R
                          || dest.type == FZ_LINK_DEST_FIT_H || dest.type == FZ_LINK_DEST_FIT_BH;
        if (hasX && std::isfinite(dest.x))
            item.x = dest.x - to.x();
        if (hasY && std::isfinite(dest.y))
            item.y = dest.y - to.y();
        result.append(item);
    }
    fz_drop_link(ctx, first);
    fz_drop_page(ctx, page);
    m_links[index] = result;
    return result;
}

QList<MuDocument::TextLine> MuDocument::textLines(int index) const
{
    QMutexLocker lock(&m_textMutex);
    fz_context *ctx = MuContext::forThisThread();
    auto *text = static_cast<fz_stext_page *>(textPage(ctx, index));
    if (!text)
        return {};
    const QPointF o = origin(index);
    QList<TextLine> lines;
    for (fz_stext_block *block = text->first_block; block; block = block->next) {
        if (block->type != FZ_STEXT_BLOCK_TEXT)
            continue;
        for (fz_stext_line *line = block->u.t.first_line; line; line = line->next) {
            const fz_rect r = line->bbox;
            if (r.x1 - r.x0 <= 0.5f || r.y1 - r.y0 <= 0.5f)
                continue;
            lines.append({lineText(line), QRectF(r.x0 - o.x(), r.y0 - o.y(), r.x1 - r.x0, r.y1 - r.y0)});
        }
    }
    return lines;
}

QString MuDocument::textInRect(int index, QRectF rect) const
{
    QMutexLocker lock(&m_textMutex);
    fz_context *ctx = MuContext::forThisThread();
    auto *text = static_cast<fz_stext_page *>(textPage(ctx, index));
    if (!text)
        return {};
    const QPointF o = origin(index);
    const fz_rect area = fz_make_rect(float(rect.left() + o.x()), float(rect.top() + o.y()),
                                      float(rect.right() + o.x()), float(rect.bottom() + o.y()));
    char *copied = nullptr;
    fz_var(copied);
    fz_try(ctx)
    {
        copied = fz_copy_rectangle(ctx, text, area, 0);
    }
    fz_catch(ctx)
    {
        return {};
    }
    const QString result = QString::fromUtf8(copied);
    fz_free(ctx, copied);
    return result;
}

QString MuDocument::metadata(const char *key) const
{
    QMutexLocker lock(&m_mutex);
    if (!m_doc)
        return {};
    fz_context *ctx = MuContext::forThisThread();
    char buffer[1024];
    int length = -1;
    fz_try(ctx)
    {
        length = fz_lookup_metadata(ctx, m_doc, key, buffer, int(sizeof buffer));
    }
    fz_catch(ctx)
    {
        length = -1;
    }
    if (length <= 0)
        return {};
    return QString::fromUtf8(buffer).trimmed();
}

// ---- Annotations ----------------------------------------------------------------
//
// Annotations are created and edited as the Apple app does (AnnotationFactory.swift), so
// files move between the two: Highlight/Underline/StrikeOut with one quad per line, Text
// notes with the "Note" icon, Ink, and unfilled Square for areas. MuPDF writes their
// appearance streams. No author (/T) is set: it would put the user's name in the file.
//
// Coordinates: page coordinates as elsewhere here (points from the page's top-left);
// MuPDF's annotation calls take its page space, which is ours plus the page's origin.

namespace {

pdf_document *pdfDocument(fz_context *ctx, fz_document *doc)
{
    pdf_document *pdf = nullptr;
    fz_try(ctx)
        pdf = pdf_specifics(ctx, doc);
    fz_catch(ctx)
        pdf = nullptr;
    return pdf;
}

MuDocument::AnnotationKind kindOf(enum pdf_annot_type type)
{
    switch (type) {
    case PDF_ANNOT_HIGHLIGHT: return MuDocument::AnnotationKind::Highlight;
    case PDF_ANNOT_UNDERLINE: return MuDocument::AnnotationKind::Underline;
    case PDF_ANNOT_STRIKE_OUT: return MuDocument::AnnotationKind::StrikeOut;
    case PDF_ANNOT_TEXT: return MuDocument::AnnotationKind::Note;
    case PDF_ANNOT_INK: return MuDocument::AnnotationKind::Ink;
    case PDF_ANNOT_SQUARE: return MuDocument::AnnotationKind::Area;
    default: return MuDocument::AnnotationKind::Other;
    }
}

bool listed(enum pdf_annot_type type)
{
    // Links are read with links(); form fields and popups belong to other things.
    return type != PDF_ANNOT_LINK && type != PDF_ANNOT_WIDGET && type != PDF_ANNOT_POPUP;
}

QColor colorFrom(int n, const float c[4])
{
    switch (n) {
    case 1: return QColor::fromRgbF(c[0], c[0], c[0]);
    case 3: return QColor::fromRgbF(c[0], c[1], c[2]);
    case 4: return QColor::fromCmykF(c[0], c[1], c[2], c[3]).toRgb();
    default: return {};
    }
}

struct Rgb
{
    float c[3];
};

Rgb rgbOf(const QColor &color)
{
    const QColor rgb = color.toRgb();
    return {{float(rgb.redF()), float(rgb.greenF()), float(rgb.blueF())}};
}

fz_rect fzRect(QRectF r, QPointF o)
{
    return fz_make_rect(float(r.left() + o.x()), float(r.top() + o.y()),
                        float(r.right() + o.x()), float(r.bottom() + o.y()));
}

/// The annotation with PDF object number `id` on `page`, or nullptr (borrowed).
pdf_annot *findAnnot(fz_context *ctx, pdf_page *page, int id)
{
    for (pdf_annot *a = pdf_first_annot(ctx, page); a; a = pdf_next_annot(ctx, a)) {
        if (pdf_to_num(ctx, pdf_annot_obj(ctx, a)) == id)
            return a;
    }
    return nullptr;
}

/// Gives every appearance on `page` a /Resources entry. MuPDF leaves it out when a
/// drawing needs none, which the PDF format allows, but PDFKit (Preview, Safari, the
/// Apple app) then draws the annotation in black or white.
void addMissingResources(fz_context *ctx, pdf_page *page)
{
    for (pdf_annot *a = pdf_first_annot(ctx, page); a; a = pdf_next_annot(ctx, a)) {
        pdf_obj *ap = pdf_dict_get(ctx, pdf_annot_obj(ctx, a), PDF_NAME(AP));
        pdf_obj *kinds[] = {PDF_NAME(N), PDF_NAME(R), PDF_NAME(D)};
        for (pdf_obj *kind : kinds) {
            pdf_obj *entry = pdf_dict_get(ctx, ap, kind);
            // An appearance, or a dictionary of them by state.
            const int states = pdf_is_stream(ctx, entry) ? 1 : pdf_dict_len(ctx, entry);
            for (int i = 0; i < states; ++i) {
                pdf_obj *form = pdf_is_stream(ctx, entry) ? entry : pdf_dict_get_val(ctx, entry, i);
                if (pdf_is_stream(ctx, form) && !pdf_dict_get(ctx, form, PDF_NAME(Resources)))
                    pdf_dict_put_dict(ctx, form, PDF_NAME(Resources), 0);
            }
        }
    }
}

} // namespace

bool MuDocument::canAnnotate() const
{
    QMutexLocker lock(&m_mutex);
    return !m_locked && pdfDocument(MuContext::forThisThread(), m_doc) != nullptr;
}

QList<MuDocument::Annotation> MuDocument::annotations(int index) const
{
    QMutexLocker lock(&m_mutex);
    fz_context *ctx = MuContext::forThisThread();
    pdf_document *pdf = pdfDocument(ctx, m_doc);
    if (!pdf || m_locked || index < 0 || std::size_t(index) >= m_sizes.size())
        return {};
    const QPointF o = m_origins[std::size_t(index)];

    pdf_page *page = nullptr;
    pdf_annot *first = nullptr;
    fz_var(page);
    fz_try(ctx)
    {
        page = pdf_load_page(ctx, pdf, index);
        first = pdf_first_annot(ctx, page);
    }
    fz_catch(ctx)
    {
        fz_drop_page(ctx, reinterpret_cast<fz_page *>(page));
        return {};
    }

    QList<Annotation> result;
    for (pdf_annot *annot = first; annot; ) {
        // Scalars first; C++ objects are only built outside fz_try.
        enum pdf_annot_type type = PDF_ANNOT_UNKNOWN;
        fz_rect rect = fz_empty_rect;
        float color[4] = {};
        int colorCount = 0;
        float width = 0;
        int64_t modified = 0;
        const char *contents = nullptr;
        int quadCount = 0, strokeCount = 0;
        int id = 0;
        bool ok = true;
        fz_try(ctx)
        {
            type = pdf_annot_type(ctx, annot);
            id = pdf_to_num(ctx, pdf_annot_obj(ctx, annot));
            if (listed(type)) {
                rect = pdf_annot_has_rect(ctx, annot) ? pdf_annot_rect(ctx, annot) : pdf_bound_annot(ctx, annot);
                pdf_annot_color(ctx, annot, &colorCount, color);
                if (pdf_annot_has_border(ctx, annot))
                    width = pdf_annot_border_width(ctx, annot);
                modified = pdf_annot_modification_date(ctx, annot);
                contents = pdf_annot_contents(ctx, annot);
                if (pdf_annot_has_quad_points(ctx, annot))
                    quadCount = pdf_annot_quad_point_count(ctx, annot);
                if (pdf_annot_has_ink_list(ctx, annot))
                    strokeCount = pdf_annot_ink_list_count(ctx, annot);
            }
        }
        fz_catch(ctx)
            ok = false;

        if (ok && listed(type)) {
            Annotation item;
            item.id = id;
            item.kind = kindOf(type);
            item.subtype = QString::fromUtf8(pdf_string_from_annot_type(ctx, type));
            item.rect = QRectF(rect.x0 - o.x(), rect.y0 - o.y(), rect.x1 - rect.x0, rect.y1 - rect.y0);
            item.color = colorFrom(colorCount, color);
            item.width = width;
            item.contents = QString::fromUtf8(contents);
            if (modified > 0)
                item.modified = QDateTime::fromSecsSinceEpoch(modified);

            std::vector<fz_quad> quads(std::size_t(std::max(quadCount, 0)));
            fz_try(ctx)
            {
                for (int i = 0; i < quadCount; ++i)
                    quads[std::size_t(i)] = pdf_annot_quad_point(ctx, annot, i);
            }
            fz_catch(ctx)
                quads.clear();
            for (const fz_quad &q : quads) {
                const fz_rect r = fz_rect_from_quad(q);
                item.lines.append(QRectF(r.x0 - o.x(), r.y0 - o.y(), r.x1 - r.x0, r.y1 - r.y0));
            }

            for (int s = 0; s < strokeCount; ++s) {
                int count = 0;
                fz_try(ctx)
                    count = pdf_annot_ink_list_stroke_count(ctx, annot, s);
                fz_catch(ctx)
                    count = 0;
                std::vector<fz_point> points(std::size_t(std::max(count, 0)));
                fz_try(ctx)
                {
                    for (int k = 0; k < count; ++k)
                        points[std::size_t(k)] = pdf_annot_ink_list_stroke_vertex(ctx, annot, s, k);
                }
                fz_catch(ctx)
                    points.clear();
                QList<QPointF> stroke;
                for (const fz_point &p : points)
                    stroke.append(QPointF(p.x - o.x(), p.y - o.y()));
                item.strokes.append(stroke);
            }
            result.append(item);
        }

        fz_try(ctx)
            annot = pdf_next_annot(ctx, annot);
        fz_catch(ctx)
            annot = nullptr;
    }
    fz_drop_page(ctx, reinterpret_cast<fz_page *>(page));
    return result;
}

int MuDocument::undoPosition() const
{
    fz_context *ctx = MuContext::forThisThread();
    pdf_document *pdf = pdfDocument(ctx, m_doc);
    int steps = 0, position = 0;
    if (!pdf)
        return 0;
    fz_try(ctx)
        position = pdf_undoredo_state(ctx, pdf, &steps);
    fz_catch(ctx)
        position = 0;
    return position;
}

void MuDocument::pageChanged(int index)
{
    fz_context *ctx = MuContext::forThisThread();
    for (auto it = m_lists.begin(); it != m_lists.end();) {
        if (index < 0 || it->first == index) {
            fz_drop_display_list(ctx, it->second);
            it = m_lists.erase(it);
        } else {
            ++it;
        }
    }
    for (auto it = m_texts.begin(); it != m_texts.end();) {
        if (index < 0 || it->first == index) {
            fz_drop_stext_page(ctx, static_cast<fz_stext_page *>(it->second));
            it = m_texts.erase(it);
        } else {
            ++it;
        }
    }
    if (index < 0)
        ++m_allPagesRevision;
    else
        ++m_pageRevisions[index];
}

template<typename Edit>
bool MuDocument::editPage(int index, const char *name, Edit &&edit)
{
    QMutexLocker textLock(&m_textMutex);
    QMutexLocker lock(&m_mutex);
    fz_context *ctx = MuContext::forThisThread();
    pdf_document *pdf = pdfDocument(ctx, m_doc);
    if (!pdf || m_locked || index < 0 || std::size_t(index) >= m_sizes.size())
        return false;
    // An edit after undoing past the saved state drops that state from the history.
    // Within beginChanges(), MuPDF reports position 0: beginChanges() checked instead.
    if (m_openChanges == 0 && undoPosition() < m_savedPosition)
        m_savedPosition = -1;

    pdf_page *page = nullptr;
    bool began = false;
    bool ok = false;
    fz_var(page);
    fz_var(began);
    fz_var(ok);
    fz_try(ctx)
    {
        page = pdf_load_page(ctx, pdf, index);
        pdf_begin_operation(ctx, pdf, name);
        began = true;
        // `edit` makes MuPDF calls only: no C++ objects that a MuPDF error would skip.
        ok = edit(ctx, page);
        if (ok) {
            pdf_update_page(ctx, page);
            addMissingResources(ctx, page);
            pdf_end_operation(ctx, pdf);
        } else {
            pdf_abandon_operation(ctx, pdf);
        }
        began = false;
    }
    fz_always(ctx)
        fz_drop_page(ctx, reinterpret_cast<fz_page *>(page));
    fz_catch(ctx)
    {
        if (began)
            pdf_abandon_operation(ctx, pdf);
        ok = false;
        qWarning("Could not edit page %d: %s", index, qPrintable(caught(ctx)));
    }
    if (ok)
        pageChanged(index);
    return ok;
}

template<typename Edit>
bool MuDocument::editAnnotation(int index, int id, const char *name, Edit &&edit)
{
    return editPage(index, name, [&](fz_context *ctx, pdf_page *page) {
        pdf_annot *annot = findAnnot(ctx, page, id);
        if (!annot)
            return false;
        edit(ctx, annot);
        pdf_set_annot_modification_date(ctx, annot, int64_t(time(nullptr)));
        return true;
    });
}

int MuDocument::addMarkup(int index, AnnotationKind kind, const QList<QRectF> &lines, const QColor &color)
{
    enum pdf_annot_type type;
    const char *name;
    switch (kind) {
    case AnnotationKind::Highlight: type = PDF_ANNOT_HIGHLIGHT; name = "Highlight"; break;
    case AnnotationKind::Underline: type = PDF_ANNOT_UNDERLINE; name = "Underline"; break;
    case AnnotationKind::StrikeOut: type = PDF_ANNOT_STRIKE_OUT; name = "Strikethrough"; break;
    default: return 0;
    }
    if (lines.isEmpty())
        return 0;
    const QPointF o = origin(index);
    std::vector<fz_quad> quads;
    for (const QRectF &line : lines)
        quads.push_back(fz_quad_from_rect(fzRect(line, o)));
    const Rgb rgb = rgbOf(color);

    int id = 0;
    editPage(index, name, [&](fz_context *ctx, pdf_page *page) {
        pdf_annot *annot = pdf_create_annot(ctx, page, type);
        pdf_set_annot_color(ctx, annot, 3, rgb.c);
        pdf_set_annot_quad_points(ctx, annot, int(quads.size()), quads.data());
        pdf_set_annot_modification_date(ctx, annot, int64_t(time(nullptr)));
        id = pdf_to_num(ctx, pdf_annot_obj(ctx, annot));
        pdf_drop_annot(ctx, annot);
        return true;
    });
    return id;
}

int MuDocument::addNote(int index, QPointF centre, const QColor &color, const QString &text)
{
    // MuPDF draws note icons 20 points square and fits the rectangle to that (the Apple
    // app uses 22): use its size so the note stays centred where it was put.
    constexpr qreal size = 20;
    const QPointF o = origin(index);
    const fz_rect rect = fzRect(QRectF(centre.x() - size / 2, centre.y() - size / 2, size, size), o);
    const Rgb rgb = rgbOf(color);
    const QByteArray utf8 = text.toUtf8();

    int id = 0;
    editPage(index, "Add Note", [&](fz_context *ctx, pdf_page *page) {
        pdf_annot *annot = pdf_create_annot(ctx, page, PDF_ANNOT_TEXT);
        pdf_set_annot_rect(ctx, annot, rect);
        pdf_set_annot_icon_name(ctx, annot, "Note");
        pdf_set_annot_color(ctx, annot, 3, rgb.c);
        pdf_set_annot_contents(ctx, annot, utf8.constData());
        pdf_set_annot_modification_date(ctx, annot, int64_t(time(nullptr)));
        id = pdf_to_num(ctx, pdf_annot_obj(ctx, annot));
        pdf_drop_annot(ctx, annot);
        return true;
    });
    return id;
}

int MuDocument::addInk(int index, const QList<QList<QPointF>> &strokes, const QColor &color, qreal width)
{
    const QPointF o = origin(index);
    std::vector<int> counts;
    std::vector<fz_point> points;
    for (const QList<QPointF> &stroke : strokes) {
        if (stroke.size() < 2)
            continue;
        counts.push_back(int(stroke.size()));
        for (const QPointF &p : stroke)
            points.push_back(fz_make_point(float(p.x() + o.x()), float(p.y() + o.y())));
    }
    if (counts.empty())
        return 0;
    const Rgb rgb = rgbOf(color);

    int id = 0;
    editPage(index, "Draw", [&](fz_context *ctx, pdf_page *page) {
        pdf_annot *annot = pdf_create_annot(ctx, page, PDF_ANNOT_INK);
        pdf_set_annot_border_width(ctx, annot, float(width));
        pdf_set_annot_color(ctx, annot, 3, rgb.c);
        pdf_set_annot_ink_list(ctx, annot, int(counts.size()), counts.data(), points.data());
        pdf_set_annot_modification_date(ctx, annot, int64_t(time(nullptr)));
        id = pdf_to_num(ctx, pdf_annot_obj(ctx, annot));
        pdf_drop_annot(ctx, annot);
        return true;
    });
    return id;
}

int MuDocument::addArea(int index, QRectF rect, const QColor &color, qreal width)
{
    if (rect.isEmpty())
        return 0;
    // Readers draw the border just inside the rectangle: grow it by half the line width
    // so the line is centred on `rect`.
    const fz_rect bounds = fzRect(rect.adjusted(-width / 2, -width / 2, width / 2, width / 2), origin(index));
    const Rgb rgb = rgbOf(color);

    int id = 0;
    editPage(index, "Mark Area", [&](fz_context *ctx, pdf_page *page) {
        pdf_annot *annot = pdf_create_annot(ctx, page, PDF_ANNOT_SQUARE);
        pdf_set_annot_rect(ctx, annot, bounds);
        pdf_set_annot_border_width(ctx, annot, float(width));
        pdf_set_annot_color(ctx, annot, 3, rgb.c);
        pdf_set_annot_modification_date(ctx, annot, int64_t(time(nullptr)));
        id = pdf_to_num(ctx, pdf_annot_obj(ctx, annot));
        pdf_drop_annot(ctx, annot);
        return true;
    });
    return id;
}

bool MuDocument::setAnnotationColor(int index, int id, const QColor &color)
{
    const Rgb rgb = rgbOf(color);
    return editAnnotation(index, id, "Change Colour", [&](fz_context *ctx, pdf_annot *annot) {
        pdf_set_annot_color(ctx, annot, 3, rgb.c);
    });
}

bool MuDocument::setAnnotationWidth(int index, int id, qreal width)
{
    return editAnnotation(index, id, "Change Width", [&](fz_context *ctx, pdf_annot *annot) {
        // An area keeps its line centred where it was.
        if (pdf_annot_type(ctx, annot) == PDF_ANNOT_SQUARE) {
            const float grow = float(width - pdf_annot_border_width(ctx, annot)) / 2;
            fz_rect r = pdf_annot_rect(ctx, annot);
            r = fz_make_rect(r.x0 - grow, r.y0 - grow, r.x1 + grow, r.y1 + grow);
            pdf_set_annot_rect(ctx, annot, r);
        }
        pdf_set_annot_border_width(ctx, annot, float(width));
    });
}

bool MuDocument::setAnnotationContents(int index, int id, const QString &text)
{
    const QByteArray utf8 = text.toUtf8();
    return editAnnotation(index, id, text.trimmed().isEmpty() ? "Delete Note" : "Edit Note",
                          [&](fz_context *ctx, pdf_annot *annot) {
        pdf_set_annot_contents(ctx, annot, utf8.constData());
    });
}

bool MuDocument::moveAnnotation(int index, int id, QPointF delta)
{
    const float dx = float(delta.x()), dy = float(delta.y());
    return editAnnotation(index, id, "Move", [&](fz_context *ctx, pdf_annot *annot) {
        if (pdf_annot_has_ink_list(ctx, annot)) {
            // Move every point; MuPDF then fits the rectangle around them.
            const int strokes = pdf_annot_ink_list_count(ctx, annot);
            int total = 0;
            for (int s = 0; s < strokes; ++s)
                total += pdf_annot_ink_list_stroke_count(ctx, annot, s);
            int *counts = static_cast<int *>(fz_malloc(ctx, sizeof(int) * size_t(std::max(strokes, 1))));
            fz_point *points = static_cast<fz_point *>(fz_malloc(ctx, sizeof(fz_point) * size_t(std::max(total, 1))));
            fz_try(ctx)
            {
                int n = 0;
                for (int s = 0; s < strokes; ++s) {
                    counts[s] = pdf_annot_ink_list_stroke_count(ctx, annot, s);
                    for (int k = 0; k < counts[s]; ++k) {
                        const fz_point p = pdf_annot_ink_list_stroke_vertex(ctx, annot, s, k);
                        points[n++] = fz_make_point(p.x + dx, p.y + dy);
                    }
                }
                pdf_set_annot_ink_list(ctx, annot, strokes, counts, points);
            }
            fz_always(ctx)
            {
                fz_free(ctx, counts);
                fz_free(ctx, points);
            }
            fz_catch(ctx)
                fz_rethrow(ctx);
        } else {
            const fz_rect r = pdf_annot_rect(ctx, annot);
            pdf_set_annot_rect(ctx, annot, fz_make_rect(r.x0 + dx, r.y0 + dy, r.x1 + dx, r.y1 + dy));
        }
    });
}

bool MuDocument::setAreaRect(int index, int id, QRectF rect)
{
    if (rect.isEmpty())
        return false;
    const QPointF o = origin(index);
    return editAnnotation(index, id, "Resize", [&](fz_context *ctx, pdf_annot *annot) {
        const float half = pdf_annot_border_width(ctx, annot) / 2;
        fz_rect r = fzRect(rect, o);
        r = fz_make_rect(r.x0 - half, r.y0 - half, r.x1 + half, r.y1 + half);
        pdf_set_annot_rect(ctx, annot, r);
    });
}

bool MuDocument::removeAnnotation(int index, int id)
{
    return editPage(index, "Delete", [&](fz_context *ctx, pdf_page *page) {
        pdf_annot *annot = findAnnot(ctx, page, id);
        if (!annot)
            return false;
        pdf_delete_annot(ctx, page, annot);
        return true;
    });
}

void MuDocument::beginChanges(const QString &name)
{
    QMutexLocker lock(&m_mutex);
    fz_context *ctx = MuContext::forThisThread();
    pdf_document *pdf = pdfDocument(ctx, m_doc);
    if (!pdf)
        return;
    if (m_openChanges++ == 0) {
        if (undoPosition() < m_savedPosition)
            m_savedPosition = -1;
        m_changesName = name.toUtf8();
        fz_try(ctx)
            pdf_begin_operation(ctx, pdf, m_changesName.constData());
        fz_catch(ctx)
            m_openChanges = 0;
    }
}

void MuDocument::endChanges()
{
    QMutexLocker lock(&m_mutex);
    fz_context *ctx = MuContext::forThisThread();
    pdf_document *pdf = pdfDocument(ctx, m_doc);
    if (!pdf || m_openChanges == 0)
        return;
    if (--m_openChanges == 0) {
        fz_try(ctx)
            pdf_end_operation(ctx, pdf);
        fz_catch(ctx)
        {
        }
    }
}

bool MuDocument::canUndo() const
{
    QMutexLocker lock(&m_mutex);
    fz_context *ctx = MuContext::forThisThread();
    pdf_document *pdf = pdfDocument(ctx, m_doc);
    int can = 0;
    if (pdf) {
        fz_try(ctx)
            can = pdf_can_undo(ctx, pdf);
        fz_catch(ctx)
            can = 0;
    }
    return can != 0;
}

bool MuDocument::canRedo() const
{
    QMutexLocker lock(&m_mutex);
    fz_context *ctx = MuContext::forThisThread();
    pdf_document *pdf = pdfDocument(ctx, m_doc);
    int can = 0;
    if (pdf) {
        fz_try(ctx)
            can = pdf_can_redo(ctx, pdf);
        fz_catch(ctx)
            can = 0;
    }
    return can != 0;
}

namespace {
QString stepName(fz_context *ctx, pdf_document *pdf, int step)
{
    const char *name = nullptr;
    fz_try(ctx)
        name = pdf_undoredo_step(ctx, pdf, step);
    fz_catch(ctx)
        name = nullptr;
    return QString::fromUtf8(name);
}
} // namespace

QString MuDocument::undoName() const
{
    QMutexLocker lock(&m_mutex);
    fz_context *ctx = MuContext::forThisThread();
    pdf_document *pdf = pdfDocument(ctx, m_doc);
    const int position = undoPosition();
    return pdf && position > 0 ? stepName(ctx, pdf, position - 1) : QString();
}

QString MuDocument::redoName() const
{
    QMutexLocker lock(&m_mutex);
    fz_context *ctx = MuContext::forThisThread();
    pdf_document *pdf = pdfDocument(ctx, m_doc);
    if (!pdf)
        return {};
    int steps = 0, position = 0;
    fz_try(ctx)
        position = pdf_undoredo_state(ctx, pdf, &steps);
    fz_catch(ctx)
        return {};
    return position < steps ? stepName(ctx, pdf, position) : QString();
}

bool MuDocument::undo()
{
    QMutexLocker textLock(&m_textMutex);
    QMutexLocker lock(&m_mutex);
    fz_context *ctx = MuContext::forThisThread();
    pdf_document *pdf = pdfDocument(ctx, m_doc);
    bool ok = false;
    if (pdf && m_openChanges == 0) {
        fz_try(ctx)
        {
            if (pdf_can_undo(ctx, pdf)) {
                pdf_undo(ctx, pdf);
                ok = true;
            }
        }
        fz_catch(ctx)
            ok = false;
    }
    // Which pages it touched isn't known: redraw them all.
    if (ok)
        pageChanged(-1);
    return ok;
}

bool MuDocument::redo()
{
    QMutexLocker textLock(&m_textMutex);
    QMutexLocker lock(&m_mutex);
    fz_context *ctx = MuContext::forThisThread();
    pdf_document *pdf = pdfDocument(ctx, m_doc);
    bool ok = false;
    if (pdf && m_openChanges == 0) {
        fz_try(ctx)
        {
            if (pdf_can_redo(ctx, pdf)) {
                pdf_redo(ctx, pdf);
                ok = true;
            }
        }
        fz_catch(ctx)
            ok = false;
    }
    if (ok)
        pageChanged(-1);
    return ok;
}

quint64 MuDocument::pageRevision(int index) const
{
    QMutexLocker lock(&m_mutex);
    const auto found = m_pageRevisions.find(index);
    return m_allPagesRevision + (found != m_pageRevisions.end() ? found->second : 0);
}

bool MuDocument::isModified() const
{
    QMutexLocker lock(&m_mutex);
    return pdfDocument(MuContext::forThisThread(), m_doc) && undoPosition() != m_savedPosition;
}

bool MuDocument::save(const QString &path, QString *error)
{
    QByteArray bytes;
    {
        QMutexLocker lock(&m_mutex);
        fz_context *ctx = MuContext::forThisThread();
        pdf_document *pdf = pdfDocument(ctx, m_doc);
        if (!pdf || m_locked) {
            *error = QStringLiteral("This document can't be saved.");
            return false;
        }
        fz_buffer *buffer = nullptr;
        fz_output *out = nullptr;
        fz_var(buffer);
        fz_var(out);
        bool ok = true;
        fz_try(ctx)
        {
            // A full rewrite that keeps the objects, their compression and any encryption.
            pdf_write_options options = pdf_default_write_options;
            options.do_encrypt = PDF_ENCRYPT_KEEP;
            buffer = fz_new_buffer(ctx, 1 << 20);
            out = fz_new_output_with_buffer(ctx, buffer);
            pdf_write_document(ctx, pdf, out, &options);
            fz_close_output(ctx, out);
        }
        fz_always(ctx)
            fz_drop_output(ctx, out);
        fz_catch(ctx)
        {
            *error = caught(ctx);
            ok = false;
        }
        if (ok) {
            unsigned char *data = nullptr;
            const size_t length = fz_buffer_storage(ctx, buffer, &data);
            bytes = QByteArray(reinterpret_cast<const char *>(data), qsizetype(length));
        }
        fz_drop_buffer(ctx, buffer);
        if (!ok)
            return false;
    }

    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly) || file.write(bytes) != bytes.size() || !file.commit()) {
        *error = file.errorString();
        return false;
    }
    QMutexLocker lock(&m_mutex);
    m_savedPosition = undoPosition();
    return true;
}
