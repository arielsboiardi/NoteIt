// SPDX-License-Identifier: GPL-3.0-or-later
#include "LinkPreviewer.h"

#include <QCoreApplication>
#include <QRegularExpression>

#include <algorithm>
#include <cmath>

namespace {

/// Display zoom of previews relative to the page, and their largest size.
constexpr qreal kDisplayScale = 1.4;
constexpr qreal kMaxWidth = 640;
constexpr qreal kMaxHeight = 380;

/// A piece of text starting with "12." or "[12]" (not "12.5").
const QRegularExpression &entryPattern()
{
    static const QRegularExpression pattern(QStringLiteral(R"(^\s*\[?(\d{1,3})(?:\.|\])(?!\d))"));
    return pattern;
}

std::optional<int> entryNumber(const QString &text)
{
    const QRegularExpressionMatch match = entryPattern().match(text);
    if (!match.hasMatch())
        return std::nullopt;
    return match.captured(1).toInt();
}

bool isNumberOnly(const QString &text)
{
    const QRegularExpressionMatch match = entryPattern().match(text);
    return match.hasMatch() && text.mid(match.capturedEnd()).trimmed().isEmpty();
}

qreal overlapY(const QRectF &a, const QRectF &b) { return std::min(a.bottom(), b.bottom()) - std::max(a.top(), b.top()); }
qreal overlapX(const QRectF &a, const QRectF &b) { return std::min(a.right(), b.right()) - std::max(a.left(), b.left()); }
bool sameRow(const QRectF &a, const QRectF &b) { return overlapY(a, b) > 0.5 * std::min(a.height(), b.height()); }

QString tr(const char *text) { return QCoreApplication::translate("LinkPreviewer", text); }

} // namespace

std::optional<LinkPreviewer::Preview> LinkPreviewer::preview(int page, const MuDocument::Link &link)
{
    if (!link.uri.isEmpty()) {
        Preview preview;
        preview.uri = link.uri;
        preview.caption = link.uri;
        return preview;
    }
    if (link.page < 0)
        return std::nullopt;
    const QString pageCaption = tr("Page %1").arg(link.page + 1);
    const bool hasPoint = std::isfinite(link.y);

    // Page-only target that is a numbered list: zoom to the entry the link's number names.
    if (!hasPoint) {
        if (const auto number = citationNumber(page, link)) {
            if (const auto entry = listEntry(*number, link.page))
                return render(link.page, *entry, tr("Reference %1 · page %2").arg(*number).arg(link.page + 1));
        }
    }
    if (hasPoint)
        return render(link.page, regionAround(QPointF(0, link.y), link.page), pageCaption);
    // Nothing more specific: a small view of the whole page.
    const QSizeF size = m_document->pageSize(link.page);
    return render(link.page, QRectF(QPointF(0, 0), size), pageCaption, 300);
}

/// A strip across the page's text area, starting just above the target point. The
/// width is the text area, not a guess at a column: the target may be an equation or a
/// figure spanning columns.
QRectF LinkPreviewer::regionAround(QPointF point, int page)
{
    const QSizeF size = m_document->pageSize(page);
    const QRectF text = textArea(page);
    const qreal height = 150;
    const qreal top = std::max<qreal>(0, point.y() - 8);
    return QRectF(text.left(), top, text.width(), std::min(height, size.height() - top));
}

/// Horizontal extent of the page's text, with a little padding; the page if it has none.
QRectF LinkPreviewer::textArea(int page)
{
    if (auto found = m_textAreas.constFind(page); found != m_textAreas.constEnd())
        return *found;
    const QRectF box(QPointF(0, 0), m_document->pageSize(page));
    QRectF area = box;
    const auto &lines = pieces(page);
    if (!lines.isEmpty()) {
        QRectF united = lines.first().bounds;
        for (const auto &line : lines)
            united = united.united(line.bounds);
        area = QRectF(united.left() - 8, box.top(), united.width() + 16, box.height()).intersected(box);
    }
    m_textAreas.insert(page, area);
    return area;
}

/// The text of the link, if it's a plain citation number like "12" or "[12]".
std::optional<int> LinkPreviewer::citationNumber(int page, const MuDocument::Link &link) const
{
    QString text = m_document->textInRect(page, link.rect);
    static const QRegularExpression trim(QStringLiteral(R"(^[\[\](),\s]+|[\[\](),\s]+$)"));
    text.remove(trim);
    if (text.size() < 1 || text.size() > 3 || !std::all_of(text.cbegin(), text.cend(), [](QChar c) { return c.isDigit(); }))
        return std::nullopt;
    return text.toInt();
}

/// The entry numbered `number` on `page`, if the page is a numbered list (such as
/// references). Found from the entry itself, assuming neither a column count nor the
/// PDF's text order:
/// 1. the number ("12.") and the text right of it on the same line;
/// 2. then line by line downwards, the text lying horizontally under the entry;
/// 3. stopping at the next numbered entry or at a gap larger than a line.
std::optional<QRectF> LinkPreviewer::listEntry(int number, int page)
{
    const auto &lines = pieces(page);
    int numbered = 0;
    const MuDocument::TextLine *start = nullptr;
    for (const auto &line : lines) {
        if (const auto n = entryNumber(line.text)) {
            ++numbered;
            if (*n == number && !start)
                start = &line;
        }
    }
    // A page with a few stray lines starting "2. " isn't a list.
    if (numbered < 3 || !start)
        return std::nullopt;

    const QRectF numberBox = start->bounds;
    const auto isEntryStart = [&](const MuDocument::TextLine &line) {
        return std::abs(line.bounds.left() - numberBox.left()) < 3 && entryPattern().match(line.text).hasMatch();
    };

    // 1. The first line: the number, plus the nearest text to its right when the number
    //    stands alone (as when the PDF positions numbers separately).
    QRectF entry = numberBox;
    if (isNumberOnly(start->text)) {
        const MuDocument::TextLine *firstText = nullptr;
        for (const auto &line : lines) {
            if (sameRow(line.bounds, numberBox) && line.bounds.left() >= numberBox.right() - 1
                && (!firstText || line.bounds.left() < firstText->bounds.left()))
                firstText = &line;
        }
        if (!firstText)
            return std::nullopt;
        entry = entry.united(firstText->bounds);
    }
    QRectF lastRow = entry;
    const qreal lineHeight = entry.height();

    // 2–3. Following lines that sit under the entry (y grows downwards here).
    for (int i = 0; i < 20; ++i) {
        const MuDocument::TextLine *top = nullptr;
        for (const auto &line : lines) {
            if (line.bounds.center().y() > lastRow.bottom()
                && overlapX(line.bounds, entry) > 0.5 * std::min(line.bounds.width(), entry.width())
                && (!top || line.bounds.top() < top->bounds.top()))
                top = &line;
        }
        if (!top || top->bounds.top() - lastRow.bottom() >= lineHeight)
            break;
        QRectF rowRect;
        bool startsEntry = false;
        for (const auto &line : lines) {
            if (line.bounds.center().y() > lastRow.bottom() && sameRow(line.bounds, top->bounds)
                && overlapX(line.bounds, entry) > 0.5 * std::min(line.bounds.width(), entry.width())) {
                startsEntry = startsEntry || isEntryStart(line);
                rowRect = rowRect.isNull() ? line.bounds : rowRect.united(line.bounds);
            }
        }
        if (startsEntry)
            break;
        entry = entry.united(rowRect);
        lastRow = rowRect;
    }
    const QRectF box(QPointF(0, 0), m_document->pageSize(page));
    return entry.adjusted(-6, -2.5, 6, 2.5).intersected(box);
}

const QList<MuDocument::TextLine> &LinkPreviewer::pieces(int page)
{
    auto found = m_pieces.find(page);
    if (found == m_pieces.end())
        found = m_pieces.insert(page, m_document->textLines(page));
    return *found;
}

std::optional<LinkPreviewer::Preview> LinkPreviewer::render(int page, QRectF region, const QString &caption,
                                                           qreal maxWidth) const
{
    if (region.width() <= 1 || region.height() <= 1)
        return std::nullopt;
    QSizeF size = region.size() * kDisplayScale;
    const qreal fit = std::min({qreal(1), (maxWidth > 0 ? maxWidth : kMaxWidth) / size.width(), kMaxHeight / size.height()});
    size = QSizeF(std::round(size.width() * fit), std::round(size.height() * fit));
    Preview preview;
    preview.page = page;
    preview.region = region;
    preview.size = size;
    preview.caption = caption;
    return preview;
}
