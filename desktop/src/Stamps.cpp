// SPDX-License-Identifier: GPL-3.0-or-later
#include "Stamps.h"

#include <QCache>
#include <QMutex>

#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFontDatabase>
#include <QFontMetricsF>
#include <QImageReader>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QPainter>
#include <QStandardPaths>
#include <QUrl>
#include <QUuid>

namespace {

struct Standard
{
    const char *name;
    const char *title;
    const char *color;
};

// As the Apple app has them: green for approval, red for warnings, blue otherwise.
const Standard kStandard[] = {
    {"Approved", QT_TRANSLATE_NOOP("Stamps", "APPROVED"), "green"},
    {"NotApproved", QT_TRANSLATE_NOOP("Stamps", "NOT APPROVED"), "red"},
    {"Draft", QT_TRANSLATE_NOOP("Stamps", "DRAFT"), "blue"},
    {"Final", QT_TRANSLATE_NOOP("Stamps", "FINAL"), "green"},
    {"Confidential", QT_TRANSLATE_NOOP("Stamps", "CONFIDENTIAL"), "red"},
    {"ForComment", QT_TRANSLATE_NOOP("Stamps", "FOR COMMENT"), "blue"},
    {"ForPublicRelease", QT_TRANSLATE_NOOP("Stamps", "FOR PUBLIC RELEASE"), "green"},
    {"NotForPublicRelease", QT_TRANSLATE_NOOP("Stamps", "NOT FOR PUBLIC RELEASE"), "red"},
    {"AsIs", QT_TRANSLATE_NOOP("Stamps", "AS IS"), "blue"},
    {"Departmental", QT_TRANSLATE_NOOP("Stamps", "DEPARTMENTAL"), "blue"},
    {"Experimental", QT_TRANSLATE_NOOP("Stamps", "EXPERIMENTAL"), "blue"},
    {"Expired", QT_TRANSLATE_NOOP("Stamps", "EXPIRED"), "red"},
    {"Sold", QT_TRANSLATE_NOOP("Stamps", "SOLD"), "green"},
    {"TopSecret", QT_TRANSLATE_NOOP("Stamps", "TOP SECRET"), "red"},
};

/// The colours stamps and signatures come in (the Apple app's), by name, or one the
/// user picked ("#rrggbb").
QColor stampColor(const QString &name)
{
    if (name.startsWith(QLatin1Char('#')) && QColor::isValidColorName(name))
        return QColor::fromString(name);
    if (name == QLatin1String("red"))
        return QColor::fromRgbF(0.80f, 0.12f, 0.12f);
    if (name == QLatin1String("green"))
        return QColor::fromRgbF(0.10f, 0.55f, 0.22f);
    if (name == QLatin1String("blue"))
        return QColor::fromRgbF(0.12f, 0.30f, 0.75f);
    if (name == QLatin1String("navy"))
        return QColor::fromRgbF(0.07f, 0.13f, 0.42f);
    return QColor::fromRgbF(0.08f, 0.08f, 0.08f);
}

constexpr qreal kUnit = 20; // a stamp's text size

QFont stampFont(qreal size)
{
    QFont font(QStringLiteral("Helvetica"));
    font.setStyleHint(QFont::SansSerif);
    font.setBold(true);
    // In pixels, which are points here (a point size would be scaled by the screen's DPI).
    font.setPixelSize(int(size));
    return font;
}

/// One line of text as outlines, its baseline at `baseline`, centred on `centre`.
QPainterPath textOutline(const QString &text, const QFont &font, qreal centre, qreal baseline)
{
    QPainterPath path;
    const qreal width = QFontMetricsF(font).horizontalAdvance(text);
    path.addText(QPointF(centre - width / 2, baseline), font, text);
    return path;
}

/// A rounded frame round a line of text and, under it, a smaller one (a date).
MuDocument::StampDrawing boxDrawing(const QString &text, const QString &date, const QColor &color)
{
    const QFont font = stampFont(kUnit), small = stampFont(kUnit * 0.5);
    qreal width = QFontMetricsF(font).horizontalAdvance(text);
    qreal height = kUnit * 1.15;
    if (!date.isEmpty()) {
        width = std::max(width, QFontMetricsF(small).horizontalAdvance(date));
        height += kUnit * 0.6;
    }
    MuDocument::StampDrawing d;
    d.size = QSizeF(width + kUnit * 1.2, height + kUnit * 0.6);
    d.color = color;
    d.strokeWidth = kUnit * 0.15;
    const qreal inset = kUnit * 0.12;
    d.stroke.addRoundedRect(QRectF(QPointF(0, 0), d.size).adjusted(inset, inset, -inset, -inset),
                            kUnit * 0.35, kUnit * 0.35);
    d.fill = textOutline(text, font, d.size.width() / 2, kUnit * 0.3 + kUnit * 0.95);
    if (!date.isEmpty())
        d.fill.addPath(textOutline(date, small, d.size.width() / 2, d.size.height() - kUnit * 0.55));
    return d;
}

/// A drawn signature's strokes, smoothed through the midpoints between samples.
QPainterPath strokesPath(const QJsonArray &strokes)
{
    QPainterPath path;
    for (const QJsonValue &value : strokes) {
        const QJsonArray stroke = value.toArray();
        QList<QPointF> points;
        for (int i = 0; i + 1 < stroke.size(); i += 2)
            points.append(QPointF(stroke[i].toDouble(), stroke[i + 1].toDouble()));
        if (points.isEmpty())
            continue;
        path.moveTo(points.first());
        if (points.size() == 1) {
            path.lineTo(points.first() + QPointF(0.1, 0));
            continue;
        }
        for (int i = 1; i < points.size(); ++i)
            path.quadTo(points[i - 1], (points[i - 1] + points[i]) / 2);
        path.lineTo(points.last());
    }
    return path;
}

QFont signatureFont(const QString &family)
{
    QFont font;
    if (family.isEmpty() || !QFontDatabase::hasFamily(family)) {
        font.setStyleHint(QFont::Serif);
        font.setFamily(QStringLiteral("serif"));
        font.setItalic(true);
    } else {
        font.setFamily(family);
    }
    font.setPixelSize(48);
    return font;
}

QString artPath(const QString &file)
{
    return QDir(StampLibrary::folder()).filePath(QStringLiteral("Stamps/") + file);
}

/// A signature's art, read once: its mask or its PDF.
struct Art
{
    QImage mask;
    QByteArray pdf;
};

Art loadArt(const QString &file)
{
    static QMutex mutex;
    static QCache<QString, Art> cache(32);
    QMutexLocker lock(&mutex);
    if (const Art *art = cache.object(file))
        return *art;
    auto *art = new Art;
    if (file.endsWith(QLatin1String(".pdf"))) {
        QFile in(artPath(file));
        if (in.open(QIODevice::ReadOnly))
            art->pdf = in.readAll();
    } else {
        art->mask = QImage(artPath(file)).convertToFormat(QImage::Format_Grayscale8);
    }
    const Art copy = *art;
    cache.insert(file, art);
    return copy;
}

MuDocument::StampDrawing signatureDrawing(const QVariantMap &entry)
{
    MuDocument::StampDrawing d;
    d.kind = QStringLiteral("Signature");
    d.color = stampColor(entry.value(QStringLiteral("color")).toString());
    const QString artFile = entry.value(QStringLiteral("art")).toString();
    if (!artFile.isEmpty()) {
        const Art art = loadArt(artFile);
        d.size = QSizeF(entry.value(QStringLiteral("width")).toReal(), entry.value(QStringLiteral("height")).toReal());
        if (!art.pdf.isEmpty()) {
            d.vectorPdf = art.pdf;
        } else if (!art.mask.isNull()) {
            d.mask = art.mask;
            d.recolourable = true;
            if (d.size.isEmpty())
                d.size = art.mask.size();
        }
        if (d.size.isEmpty() || (d.mask.isNull() && d.vectorPdf.isEmpty()))
            d.size = QSizeF();
        return d;
    }
    d.recolourable = true;
    const QString text = entry.value(QStringLiteral("text")).toString();
    QPainterPath path;
    qreal pad = 1;
    if (!text.isEmpty()) {
        path.addText(QPointF(0, 0), signatureFont(entry.value(QStringLiteral("font")).toString()), text);
        d.fill = path;
    } else {
        const QJsonArray strokes = QJsonArray::fromVariantList(entry.value(QStringLiteral("strokes")).toList());
        path = strokesPath(strokes);
        d.strokeWidth = std::max(entry.value(QStringLiteral("height")).toReal() / 60, 1.0);
        d.stroke = path;
        pad += d.strokeWidth / 2;
    }
    QRectF box = path.boundingRect();
    if (box.isEmpty())
        box = QRectF(box.topLeft(), QSizeF(std::max<qreal>(box.width(), 1), std::max<qreal>(box.height(), 1)));
    box.adjust(-pad, -pad, pad, pad);
    d.fill.translate(-box.topLeft());
    d.stroke.translate(-box.topLeft());
    d.size = box.size();
    return d;
}

QString datedNow()
{
    const QLocale locale;
    const QDateTime now = QDateTime::currentDateTime();
    return locale.toString(now.date(), QLocale::ShortFormat) + QLatin1Char(' ')
         + locale.toString(now.time(), QLocale::ShortFormat);
}

/// A tick or a cross, for a form's boxes (as the Apple app draws them).
MuDocument::StampDrawing markDrawing(const QString &mark)
{
    MuDocument::StampDrawing d;
    d.kind = mark;
    d.size = QSizeF(20, 20);
    d.color = stampColor(QStringLiteral("black"));
    d.recolourable = true;
    d.strokeWidth = 20 * 0.13;
    const auto p = [](qreal x, qreal y) { return QPointF(x * 20, (1 - y) * 20); };
    if (mark == QLatin1String("Check")) {
        d.stroke.moveTo(p(0.12, 0.52));
        d.stroke.lineTo(p(0.38, 0.22));
        d.stroke.lineTo(p(0.88, 0.84));
    } else {
        d.stroke.moveTo(p(0.18, 0.18));
        d.stroke.lineTo(p(0.82, 0.82));
        d.stroke.moveTo(p(0.18, 0.82));
        d.stroke.lineTo(p(0.82, 0.18));
    }
    return d;
}

/// A picture as a signature's mask: grey levels where white is ink, from what is darker
/// than the paper (the median), cropped to the ink. Null when there is no ink.
QImage signatureMask(const QImage &picture)
{
    if (picture.isNull())
        return {};
    QImage source = picture;
    // At most 1600 pixels across: sharp at any size it's signed at.
    if (std::max(source.width(), source.height()) > 1600)
        source = source.scaled(1600, 1600, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    // See-through parts count as paper.
    QImage flat(source.size(), QImage::Format_ARGB32_Premultiplied);
    flat.fill(Qt::white);
    {
        QPainter painter(&flat);
        painter.drawImage(0, 0, source);
    }
    QImage grey = flat.convertToFormat(QImage::Format_Grayscale8);
    const int w = grey.width(), h = grey.height();
    if (w == 0 || h == 0)
        return {};
    qint64 histogram[256] = {};
    for (int y = 0; y < h; ++y) {
        const uchar *row = grey.constScanLine(y);
        for (int x = 0; x < w; ++x)
            ++histogram[row[x]];
    }
    const qint64 count = qint64(w) * h;
    qint64 seen = 0;
    int paper = 255;
    for (int level = 0; level < 256; ++level) {
        seen += histogram[level];
        if (seen * 2 >= count) {
            paper = level;
            break;
        }
    }
    // Ink fades in from a little darker than the paper to fully dark well below it.
    const double start = paper - 25.0, full = std::max(paper * 0.45, 1.0);
    int minX = w, minY = h, maxX = -1, maxY = -1;
    for (int y = 0; y < h; ++y) {
        uchar *row = grey.scanLine(y);
        for (int x = 0; x < w; ++x) {
            const double value = std::clamp((start - row[x]) / std::max(start - full, 1.0), 0.0, 1.0);
            row[x] = uchar(value * 255);
            if (row[x] > 24) {
                minX = std::min(minX, x); maxX = std::max(maxX, x);
                minY = std::min(minY, y); maxY = std::max(maxY, y);
            }
        }
    }
    if (maxX < minX || maxY < minY)
        return {};
    const int pad = 2;
    const QRect crop(QPoint(std::max(minX - pad, 0), std::max(minY - pad, 0)),
                     QPoint(std::min(maxX + pad, w - 1), std::min(maxY + pad, h - 1)));
    return grey.copy(crop);
}

QString prefix(const QString &choice) { return choice.section(QLatin1Char(':'), 0, 0); }
QString suffix(const QString &choice) { return choice.section(QLatin1Char(':'), 1); }

} // namespace

StampLibrary *StampLibrary::instance()
{
    static StampLibrary *library = new StampLibrary;
    return library;
}

StampLibrary *StampLibrary::create(QQmlEngine *, QJSEngine *engine)
{
    StampLibrary *library = instance();
    engine->setObjectOwnership(library, QJSEngine::CppOwnership);
    return library;
}

StampLibrary::StampLibrary(QObject *parent) : QObject(parent)
{
    load();
}

QString StampLibrary::folder()
{
    return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
}

void StampLibrary::load()
{
    const auto read = [](const QString &name) {
        QList<QVariantMap> result;
        QFile file(QDir(folder()).filePath(name));
        if (file.open(QIODevice::ReadOnly)) {
            for (const QJsonValue &value : QJsonDocument::fromJson(file.readAll()).array())
                result.append(value.toObject().toVariantMap());
        }
        return result;
    };
    m_signatures = read(QStringLiteral("Signatures.json"));
    m_stamps = read(QStringLiteral("Stamps.json"));
}

void StampLibrary::save() const
{
    QDir().mkpath(folder());
    const auto write = [](const QString &name, const QList<QVariantMap> &entries) {
        QJsonArray array;
        for (const QVariantMap &entry : entries)
            array.append(QJsonObject::fromVariantMap(entry));
        QFile file(QDir(folder()).filePath(name));
        if (file.open(QIODevice::WriteOnly | QIODevice::Truncate))
            file.write(QJsonDocument(array).toJson());
    };
    write(QStringLiteral("Signatures.json"), m_signatures);
    write(QStringLiteral("Stamps.json"), m_stamps);
}

QVariantList StampLibrary::signatures() const
{
    QVariantList result;
    for (const QVariantMap &entry : m_signatures) {
        const QString text = entry.value(QStringLiteral("text")).toString();
        result.append(QVariantMap{{QStringLiteral("id"), "signature:" + entry.value(QStringLiteral("id")).toString()},
                                  {QStringLiteral("title"), text.isEmpty() ? tr("Signature") : text},
                                  {QStringLiteral("recolourable"),
                                   !entry.value(QStringLiteral("art")).toString().endsWith(QLatin1String(".pdf"))}});
    }
    return result;
}

QVariantList StampLibrary::stamps() const
{
    return entries(QStringLiteral("text"));
}

QVariantList StampLibrary::images() const
{
    return entries(QStringLiteral("image"));
}

QVariantList StampLibrary::entries(const QString &wanted) const
{
    QVariantList result;
    for (const QVariantMap &entry : m_stamps) {
        const QString type = entry.value(QStringLiteral("type")).toString();
        if (type != wanted)
            continue;
        result.append(QVariantMap{{QStringLiteral("id"), type + ':' + entry.value(QStringLiteral("id")).toString()},
                                  {QStringLiteral("title"), entry.value(type == QLatin1String("text")
                                                                ? QStringLiteral("text") : QStringLiteral("name"))}});
    }
    return result;
}

QVariantList StampLibrary::standardStamps() const
{
    QVariantList result;
    for (const Standard &s : kStandard) {
        result.append(QVariantMap{{QStringLiteral("id"), QStringLiteral("standard:") + QLatin1String(s.name)},
                                  {QStringLiteral("title"), QCoreApplication::translate("Stamps", s.title)}});
    }
    return result;
}

QStringList StampLibrary::signatureFonts() const
{
    static const char *candidates[] = {
        "Segoe Script", "Lucida Handwriting", "Ink Free", "Brush Script MT", "Snell Roundhand",
        "Bradley Hand", "Savoye LET", "Zapfino", "Noteworthy", "Z003", "URW Chancery L",
        "Dancing Script", "Great Vibes", "Allura", "Sacramento", "Caveat", "Kalam",
    };
    QStringList fonts;
    for (const char *family : candidates) {
        if (QFontDatabase::hasFamily(QLatin1String(family)))
            fonts.append(QLatin1String(family));
    }
    if (fonts.isEmpty())
        fonts.append(QString()); // an italic serif
    return fonts;
}

QString StampLibrary::add(QVariantMap entry, bool signature)
{
    const QString id = QUuid::createUuid().toString(QUuid::WithoutBraces);
    entry.insert(QStringLiteral("id"), id);
    (signature ? m_signatures : m_stamps).append(entry);
    save();
    ++m_revision;
    emit changed();
    return (signature ? QStringLiteral("signature") : entry.value(QStringLiteral("type")).toString()) + ':' + id;
}

QString StampLibrary::addDrawnSignature(const QVariantList &strokes, QSizeF size, const QString &color)
{
    // Kept as flat [x, y, x, y…] lists.
    QVariantList kept;
    for (const QVariant &stroke : strokes) {
        QVariantList flat;
        for (const QVariant &point : stroke.toList()) {
            const QVariantMap map = point.toMap();
            const QPointF p = point.metaType() == QMetaType::fromType<QPointF>()
                ? point.toPointF()
                : QPointF(map.value(QStringLiteral("x")).toReal(), map.value(QStringLiteral("y")).toReal());
            flat << std::round(p.x() * 100) / 100 << std::round(p.y() * 100) / 100;
        }
        if (!flat.isEmpty())
            kept.append(QVariant(flat));
    }
    if (kept.isEmpty())
        return {};
    return add({{QStringLiteral("strokes"), kept}, {QStringLiteral("width"), size.width()},
                {QStringLiteral("height"), size.height()}, {QStringLiteral("color"), color}}, true);
}

QString StampLibrary::addTypedSignature(const QString &text, const QString &family, const QString &color)
{
    if (text.trimmed().isEmpty())
        return {};
    return add({{QStringLiteral("text"), text.trimmed()}, {QStringLiteral("font"), family},
                {QStringLiteral("color"), color}}, true);
}

QString StampLibrary::addTextStamp(const QString &text, const QString &color, bool dated)
{
    if (text.trimmed().isEmpty())
        return {};
    return add({{QStringLiteral("type"), QStringLiteral("text")}, {QStringLiteral("text"), text.trimmed()},
                {QStringLiteral("color"), color}, {QStringLiteral("dated"), dated}}, false);
}

QString StampLibrary::addImageStamp(const QUrl &url)
{
    QImageReader reader(url.toLocalFile());
    reader.setAutoTransform(true);
    QImage image = reader.read();
    if (image.isNull())
        return {};
    // At most 2048 pixels across: enough for print, without filling the document.
    if (std::max(image.width(), image.height()) > 2048)
        image = image.scaled(2048, 2048, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    const QString file = QUuid::createUuid().toString(QUuid::WithoutBraces) + QStringLiteral(".png");
    const QDir dir(QDir(folder()).filePath(QStringLiteral("Stamps")));
    QDir().mkpath(dir.path());
    if (!image.save(dir.filePath(file), "PNG"))
        return {};
    return add({{QStringLiteral("type"), QStringLiteral("image")},
                {QStringLiteral("name"), QFileInfo(url.toLocalFile()).completeBaseName()},
                {QStringLiteral("file"), file}}, false);
}

QVariantMap StampLibrary::readSignatureFile(const QUrl &url)
{
    const QString path = url.isLocalFile() ? url.toLocalFile() : url.toString();
    const QString suffix = QFileInfo(path).suffix().toLower();
    const QString file = QUuid::createUuid().toString(QUuid::WithoutBraces);
    const QDir dir(QDir(folder()).filePath(QStringLiteral("Stamps")));
    QDir().mkpath(dir.path());
    // PDF and SVG stay vectors, in their own colours.
    if (suffix == QLatin1String("pdf") || suffix == QLatin1String("svg") || suffix == QLatin1String("svgz")) {
        QSizeF size;
        const QByteArray pdf = MuDocument::vectorArt(path, &size);
        QFile out(dir.filePath(file + QStringLiteral(".pdf")));
        if (pdf.isEmpty() || size.isEmpty() || !out.open(QIODevice::WriteOnly) || out.write(pdf) != pdf.size())
            return {};
        return {{QStringLiteral("art"), file + QStringLiteral(".pdf")},
                {QStringLiteral("width"), size.width()}, {QStringLiteral("height"), size.height()},
                {QStringLiteral("vector"), true}};
    }
    QImageReader reader(path);
    reader.setAutoTransform(true);
    const QImage mask = signatureMask(reader.read());
    if (mask.isNull() || !mask.save(dir.filePath(file + QStringLiteral(".mask.png")), "PNG"))
        return {};
    return {{QStringLiteral("art"), file + QStringLiteral(".mask.png")},
            {QStringLiteral("width"), mask.width()}, {QStringLiteral("height"), mask.height()},
            {QStringLiteral("vector"), false}};
}

QString StampLibrary::addArtSignature(const QVariantMap &art, const QString &color)
{
    const QString file = art.value(QStringLiteral("art")).toString();
    if (file.isEmpty())
        return {};
    return add({{QStringLiteral("art"), file}, {QStringLiteral("width"), art.value(QStringLiteral("width"))},
                {QStringLiteral("height"), art.value(QStringLiteral("height"))},
                {QStringLiteral("color"), color}}, true);
}

void StampLibrary::discardArt(const QVariantMap &art)
{
    const QString file = art.value(QStringLiteral("art")).toString();
    if (!file.isEmpty() && !file.contains(QLatin1Char('/')))
        QFile::remove(artPath(file));
}

QString StampLibrary::artPreview(const QVariantMap &art, const QString &color) const
{
    const QString file = art.value(QStringLiteral("art")).toString();
    return file.isEmpty() ? QString() : QStringLiteral("art:") + file + QLatin1Char('|') + color;
}

QString StampLibrary::textStampPreview(const QString &text, const QString &color, bool dated) const
{
    // "draft:<colour>|<1 if dated>|<text>": the text last, as it may have a "|".
    return QStringLiteral("draft:") + color + QLatin1Char('|') + (dated ? QLatin1Char('1') : QLatin1Char('0'))
        + QLatin1Char('|') + text;
}

void StampLibrary::remove(const QString &choice)
{
    const QString id = suffix(choice);
    auto &entries = prefix(choice) == QLatin1String("signature") ? m_signatures : m_stamps;
    for (qsizetype i = 0; i < entries.size(); ++i) {
        if (entries[i].value(QStringLiteral("id")).toString() != id)
            continue;
        for (const char *key : {"file", "art"}) {
            const QString file = entries[i].value(QLatin1String(key)).toString();
            if (!file.isEmpty())
                QFile::remove(artPath(file));
        }
        entries.removeAt(i);
        save();
        ++m_revision;
        emit changed();
        return;
    }
}

bool StampLibrary::exists(const QString &choice) const
{
    return drawing(choice).has_value();
}

std::optional<MuDocument::StampDrawing> StampLibrary::drawing(const QString &choice) const
{
    const QString type = prefix(choice), id = suffix(choice);
    if (type == QLatin1String("mark")) {
        if (id != QLatin1String("Check") && id != QLatin1String("Cross"))
            return std::nullopt;
        return markDrawing(id);
    }
    // A signature's art not saved yet, for the dialog's preview: "art:<file>|<colour>".
    if (type == QLatin1String("art")) {
        const QString file = id.section(QLatin1Char('|'), 0, 0);
        const QImage mask = file.endsWith(QLatin1String(".pdf")) ? QImage() : QImage(artPath(file));
        return signatureDrawing({{QStringLiteral("art"), file}, {QStringLiteral("color"), id.section(QLatin1Char('|'), 1)},
                                 {QStringLiteral("width"), mask.width()}, {QStringLiteral("height"), mask.height()}});
    }
    // A text stamp not saved yet (textStampPreview()).
    if (type == QLatin1String("draft")) {
        const QString text = id.section(QLatin1Char('|'), 2);
        if (text.trimmed().isEmpty())
            return std::nullopt;
        MuDocument::StampDrawing d = boxDrawing(text, id.section(QLatin1Char('|'), 1, 1) == QLatin1String("1")
                                                          ? datedNow() : QString(),
                                                stampColor(id.section(QLatin1Char('|'), 0, 0)));
        d.kind = QStringLiteral("Text");
        d.recolourable = true;
        return d;
    }
    if (type == QLatin1String("standard")) {
        for (const Standard &s : kStandard) {
            if (id == QLatin1String(s.name)) {
                MuDocument::StampDrawing d = boxDrawing(QCoreApplication::translate("Stamps", s.title), {},
                                                        stampColor(QLatin1String(s.color)));
                d.kind = d.standardName = id;
                d.recolourable = true;
                return d;
            }
        }
        return std::nullopt;
    }
    const auto &entries = type == QLatin1String("signature") ? m_signatures : m_stamps;
    for (const QVariantMap &entry : entries) {
        if (entry.value(QStringLiteral("id")).toString() != id)
            continue;
        if (type == QLatin1String("signature"))
            return signatureDrawing(entry);
        if (type == QLatin1String("text") && entry.value(QStringLiteral("type")) == type) {
            MuDocument::StampDrawing d = boxDrawing(entry.value(QStringLiteral("text")).toString(),
                                                    entry.value(QStringLiteral("dated")).toBool() ? datedNow() : QString(),
                                                    stampColor(entry.value(QStringLiteral("color")).toString()));
            d.kind = QStringLiteral("Text");
            d.recolourable = true;
            return d;
        }
        if (type == QLatin1String("image") && entry.value(QStringLiteral("type")) == type) {
            MuDocument::StampDrawing d;
            d.kind = QStringLiteral("Image");
            d.image = QImage(QDir(folder()).filePath(QStringLiteral("Stamps/") + entry.value(QStringLiteral("file")).toString()));
            if (d.image.isNull())
                return std::nullopt;
            d.size = d.image.size();
            return d;
        }
    }
    return std::nullopt;
}

QSizeF StampLibrary::naturalSize(const QString &choice) const
{
    const auto d = drawing(choice);
    if (!d)
        return {};
    QSizeF size = d->size;
    if (d->kind == QLatin1String("Signature")) // signatures start 40 points tall
        size = QSizeF(std::max(size.width() * 40 / std::max<qreal>(size.height(), 1), 20.0), 40);
    else if (d->kind == QLatin1String("Check") || d->kind == QLatin1String("Cross")) // a box's size
        size = QSizeF(14, 14);
    else if (d->kind == QLatin1String("Image")) // pictures at most 200 by 150
        size.scale(QSizeF(std::min<qreal>(size.width(), 200), std::min<qreal>(size.height(), 150)), Qt::KeepAspectRatio);
    return size;
}

void StampLibrary::paint(QPainter &painter, const MuDocument::StampDrawing &d, const QRectF &rect)
{
    if (d.size.isEmpty())
        return;
    const qreal scale = std::min(rect.width() / d.size.width(), rect.height() / d.size.height());
    painter.save();
    painter.setRenderHint(QPainter::Antialiasing);
    painter.setRenderHint(QPainter::SmoothPixmapTransform);
    painter.translate(rect.center().x() - d.size.width() * scale / 2, rect.center().y() - d.size.height() * scale / 2);
    painter.scale(scale, scale);
    if (!d.image.isNull())
        painter.drawImage(QRectF(QPointF(0, 0), d.size), d.image);
    if (!d.mask.isNull()) {
        QImage ink(d.mask.size(), QImage::Format_ARGB32);
        ink.fill(d.color);
        ink.setAlphaChannel(d.mask);
        painter.drawImage(QRectF(QPointF(0, 0), d.size), ink);
    }
    if (!d.vectorPdf.isEmpty()) {
        const int pixels = std::clamp(int(std::ceil(rect.height() * std::max(painter.device()->devicePixelRatioF(), 1.0)
                                                    * painter.worldTransform().m22() / scale)), 8, 1024);
        const QImage art = MuDocument::renderVectorArt(d.vectorPdf, pixels);
        painter.drawImage(QRectF(QPointF(0, 0), d.size), art);
    }
    painter.fillPath(d.fill, d.color);
    if (!d.stroke.isEmpty()) {
        QPen pen(d.color, d.strokeWidth, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin);
        painter.strokePath(d.stroke, pen);
    }
    painter.restore();
}

QImage StampLibrary::preview(const QString &choice, int height) const
{
    const auto d = drawing(choice);
    if (!d || d->size.isEmpty())
        return {};
    height = std::clamp(height, 8, 512);
    const int width = std::clamp(int(std::ceil(d->size.width() * height / d->size.height())), 1, height * 8);
    QImage image(width, height, QImage::Format_ARGB32_Premultiplied);
    image.fill(Qt::transparent);
    QPainter painter(&image);
    paint(painter, *d, QRectF(0, 0, width, height));
    return image;
}

QImage StampImageProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize)
{
    // "<choice>?<revision>": the revision only makes the URL change with the library.
    const QString choice = QUrl::fromPercentEncoding(id.section(QLatin1Char('?'), 0, 0).toUtf8());
    const QImage image = StampLibrary::instance()->preview(choice, requestedSize.height() > 0 ? requestedSize.height() : 64);
    if (size)
        *size = image.size();
    return image;
}
