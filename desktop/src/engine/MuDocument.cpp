// SPDX-License-Identifier: GPL-3.0-or-later
#include "MuDocument.h"

extern "C" {
#include <mupdf/fitz.h>
}

#include <QMutexLocker>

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
    int needsPassword = 0;
    fz_var(doc);
    fz_try(ctx)
    {
        doc = fz_open_document(ctx, utf8Path.constData());
        needsPassword = fz_needs_password(ctx, doc);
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
