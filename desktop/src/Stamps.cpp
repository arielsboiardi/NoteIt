// SPDX-License-Identifier: GPL-3.0-or-later
#include "Stamps.h"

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

/// The colours stamps and signatures come in (the Apple app's).
QColor stampColor(const QString &name)
{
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

MuDocument::StampDrawing signatureDrawing(const QVariantMap &entry)
{
    MuDocument::StampDrawing d;
    d.kind = QStringLiteral("Signature");
    d.color = stampColor(entry.value(QStringLiteral("color")).toString());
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
                                  {QStringLiteral("title"), text.isEmpty() ? tr("Signature") : text}});
    }
    return result;
}

QVariantList StampLibrary::stamps() const
{
    QVariantList result;
    for (const QVariantMap &entry : m_stamps) {
        const QString type = entry.value(QStringLiteral("type")).toString();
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

void StampLibrary::remove(const QString &choice)
{
    const QString id = suffix(choice);
    auto &entries = prefix(choice) == QLatin1String("signature") ? m_signatures : m_stamps;
    for (qsizetype i = 0; i < entries.size(); ++i) {
        if (entries[i].value(QStringLiteral("id")).toString() != id)
            continue;
        const QString file = entries[i].value(QStringLiteral("file")).toString();
        if (!file.isEmpty())
            QFile::remove(QDir(folder()).filePath(QStringLiteral("Stamps/") + file));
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
    if (type == QLatin1String("standard")) {
        for (const Standard &s : kStandard) {
            if (id == QLatin1String(s.name)) {
                MuDocument::StampDrawing d = boxDrawing(QCoreApplication::translate("Stamps", s.title), {},
                                                        stampColor(QLatin1String(s.color)));
                d.kind = d.standardName = id;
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
