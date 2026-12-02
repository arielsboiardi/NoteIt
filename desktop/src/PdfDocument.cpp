// SPDX-License-Identifier: GPL-3.0-or-later
#include "PdfDocument.h"

#include "DocumentRegistry.h"
#include "LinkPreviewer.h"
#include "engine/MuDocument.h"

#include <QDir>
#include <QFileInfo>
#include <QLocale>
#include <QRegularExpression>
#include <QTimeZone>

#include <cmath>

PdfDocument::PdfDocument(QObject *parent)
    : QObject(parent)
{
}

PdfDocument::~PdfDocument()
{
    close();
}

void PdfDocument::setSource(const QUrl &source)
{
    if (source == m_source)
        return;
    close();
    m_source = source;
    emit sourceChanged();

    if (source.isEmpty()) {
        setStatus(Null);
        return;
    }
    if (!source.isLocalFile()) {
        setStatus(Error, tr("Only local files can be opened."));
        return;
    }

    QString error;
    m_doc = MuDocument::open(source.toLocalFile(), &error);
    if (!m_doc) {
        setStatus(Error, error.isEmpty() ? tr("The file could not be opened.") : error);
        return;
    }
    m_docId = DocumentRegistry::add(m_doc);
    setStatus(m_doc->needsPassword() ? NeedsPassword : Ready);
}

bool PdfDocument::unlock(const QString &password)
{
    if (!m_doc || m_status != NeedsPassword)
        return false;
    if (!m_doc->authenticate(password))
        return false;
    setStatus(Ready);
    return true;
}

int PdfDocument::pageCount() const
{
    return m_doc && m_status == Ready ? m_doc->pageCount() : 0;
}

qreal PdfDocument::maxPageWidth() const
{
    return m_doc && m_status == Ready ? m_doc->maxPageWidth() : 0;
}

QString PdfDocument::title() const
{
    if (!m_doc)
        return {};
    const QString title = m_status == Ready ? m_doc->title() : QString();
    return title.isEmpty() ? QFileInfo(m_source.toLocalFile()).completeBaseName() : title;
}

QString PdfDocument::fileName() const
{
    return QFileInfo(m_source.toLocalFile()).completeBaseName();
}

QSizeF PdfDocument::pageSize(int index) const
{
    return m_doc && m_status == Ready ? m_doc->pageSize(index) : QSizeF();
}

void PdfDocument::close()
{
    if (m_docId)
        DocumentRegistry::remove(m_docId);
    m_docId = 0;
    m_doc.reset();
}

void PdfDocument::setStatus(Status status, const QString &error)
{
    m_status = status;
    m_error = error;
    const bool ready = status == Ready && m_doc;
    m_outline.setItems(ready ? m_doc->outline() : std::vector<MuDocument::OutlineItem>());
    m_search.setEngine(ready ? m_doc : nullptr);
    m_previewer = ready ? std::make_unique<LinkPreviewer>(m_doc) : nullptr;
    emit statusChanged();
}

QVariantList PdfDocument::links(int page) const
{
    QVariantList result;
    if (!engine())
        return result;
    for (const MuDocument::Link &link : m_doc->links(page)) {
        result.append(QVariantMap{
            {QStringLiteral("x"), link.rect.x()},
            {QStringLiteral("y"), link.rect.y()},
            {QStringLiteral("width"), link.rect.width()},
            {QStringLiteral("height"), link.rect.height()},
            {QStringLiteral("uri"), link.uri},
            {QStringLiteral("page"), link.page},
            {QStringLiteral("targetY"), std::isfinite(link.y) ? link.y : -1.0},
        });
    }
    return result;
}

QVariantMap PdfDocument::linkPreview(int page, int link)
{
    if (!engine() || !m_previewer)
        return {};
    const QList<MuDocument::Link> links = m_doc->links(page);
    if (link < 0 || link >= links.size())
        return {};
    const auto preview = m_previewer->preview(page, links.at(link));
    if (!preview)
        return {};
    if (!preview->uri.isEmpty())
        return {{QStringLiteral("caption"), preview->caption}, {QStringLiteral("uri"), preview->uri}};
    return {
        {QStringLiteral("caption"), preview->caption},
        {QStringLiteral("page"), preview->page},
        {QStringLiteral("x"), preview->region.x()},
        {QStringLiteral("y"), preview->region.y()},
        {QStringLiteral("width"), preview->region.width()},
        {QStringLiteral("height"), preview->region.height()},
        {QStringLiteral("displayWidth"), preview->size.width()},
        {QStringLiteral("displayHeight"), preview->size.height()},
    };
}

namespace {

/// A PDF date ("D:20240131093000+01'00'", most parts optional) as a date and time.
QDateTime parsePdfDate(QString text)
{
    if (text.startsWith(QLatin1String("D:")))
        text = text.mid(2);
    static const QRegularExpression pattern(QStringLiteral(
        R"(^(\d{4})(\d{2})?(\d{2})?(\d{2})?(\d{2})?(\d{2})?([Zz+-])?(\d{2})?'?(\d{2})?)"));
    const QRegularExpressionMatch m = pattern.match(text);
    if (!m.hasMatch())
        return {};
    const auto part = [&](int i, int fallback) { return m.captured(i).isEmpty() ? fallback : m.captured(i).toInt(); };
    const QDate date(part(1, 1), part(2, 1), part(3, 1));
    const QTime time(part(4, 0), part(5, 0), part(6, 0));
    if (!date.isValid() || !time.isValid())
        return {};
    const QString sign = m.captured(7);
    if (sign.isEmpty())
        return QDateTime(date, time);
    int offset = (part(8, 0) * 60 + part(9, 0)) * 60;
    if (sign == QLatin1String("-"))
        offset = -offset;
    return QDateTime(date, time, QTimeZone::fromSecondsAheadOfUtc(offset)).toLocalTime();
}

QString formatDate(const QDateTime &date)
{
    return date.isValid() ? QLocale().toString(date, QLocale::ShortFormat) : QString();
}

QString formatSize(qint64 bytes)
{
    return QLocale().formattedDataSize(bytes, 1, QLocale::DataSizeSIFormat);
}

/// e.g. "A4 · 210 × 297 mm"
QString pageSizeText(QSizeF points)
{
    if (points.isEmpty())
        return {};
    const auto mm = [](qreal p) { return int(std::lround(p / 72 * 25.4)); };
    const int w = mm(points.width()), h = mm(points.height());
    struct Named { const char *name; int w, h; };
    static const Named named[] = {{"A4", 210, 297}, {"A5", 148, 210}, {"A3", 297, 420}, {"Letter", 216, 279}, {"Legal", 216, 356}};
    QString text = QStringLiteral("%1 × %2 mm").arg(w).arg(h);
    for (const Named &n : named) {
        if (std::abs(n.w - std::min(w, h)) <= 2 && std::abs(n.h - std::max(w, h)) <= 2)
            return QLatin1String(n.name) + QStringLiteral(" · ") + text;
    }
    return text;
}

QVariantMap section(const QString &title, const QList<std::pair<QString, QString>> &rows)
{
    QVariantList list;
    for (const auto &[label, value] : rows) {
        if (!value.isEmpty())
            list.append(QVariantMap{{QStringLiteral("label"), label}, {QStringLiteral("value"), value}});
    }
    return {{QStringLiteral("title"), title}, {QStringLiteral("rows"), list}};
}

} // namespace

QVariantList PdfDocument::info() const
{
    QVariantList sections;
    const QFileInfo file(filePath());
    if (file.exists()) {
        sections.append(section(tr("File"), {
            {tr("Name"), file.fileName()},
            {tr("Folder"), QDir::toNativeSeparators(file.absolutePath()).replace(
                 QDir::toNativeSeparators(QDir::homePath()), QStringLiteral("~"))},
            {tr("Size"), formatSize(file.size())},
            {tr("Modified"), formatDate(file.lastModified())},
        }));
    }
    if (!engine())
        return sections;
    const auto meta = [this](const char *key) { return m_doc->metadata(key); };
    QString keywords = meta("info:Keywords");
    sections.append(section(tr("Document"), {
        {tr("Title"), meta("info:Title")},
        {tr("Author"), meta("info:Author")},
        {tr("Subject"), meta("info:Subject")},
        {tr("Keywords"), keywords},
        {tr("Created"), formatDate(parsePdfDate(meta("info:CreationDate")))},
        {tr("Modified"), formatDate(parsePdfDate(meta("info:ModDate")))},
        {tr("Created with"), meta("info:Creator")},
        {tr("PDF producer"), meta("info:Producer")},
    }));
    const QString format = meta("format");
    const QString encryption = meta("encryption");
    sections.append(section(tr("Contents"), {
        {tr("Pages"), QString::number(m_doc->pageCount())},
        {tr("Page size"), pageSizeText(m_doc->pageSize(0))},
        {tr("PDF version"), format.startsWith(QLatin1String("PDF ")) ? format.mid(4) : format},
        {tr("Encrypted"), encryption.isEmpty() || encryption == QLatin1String("None") ? tr("No") : tr("Yes")},
    }));
    return sections;
}
