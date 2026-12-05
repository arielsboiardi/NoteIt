// SPDX-License-Identifier: GPL-3.0-or-later
#include "SystemFonts.h"

#include "engine/MuDocument.h"

#include <QFont>
#include <QFontDatabase>
#include <QHash>
#include <QRawFont>
#include <QtEndian>

#include <algorithm>
#include <mutex>

namespace SystemFonts {

namespace {

std::recursive_mutex g_mutex;
/// Faces by PostScript name, as found so far; and whether every face has been looked at.
QHash<QString, Face> g_faces;
bool g_scanned = false;
/// PostScript names of the families looked at so far, so each is looked at once.
QHash<QString, bool> g_familiesSeen;

QRawFont rawFont(const QString &family, const QString &style)
{
    return QRawFont::fromFont(QFontDatabase::font(family, style, 12));
}

quint16 be16(const QByteArray &data, qsizetype at)
{
    return at + 2 <= data.size() ? qFromBigEndian<quint16>(data.constData() + at) : 0;
}

/// The PostScript name (name ID 6) in a font's name table.
QString nameTablePostScriptName(const QByteArray &name)
{
    const int count = be16(name, 2);
    const int strings = be16(name, 4);
    QString mac;
    for (int i = 0; i < count; ++i) {
        const qsizetype record = 6 + qsizetype(i) * 12;
        const int platform = be16(name, record);
        const int id = be16(name, record + 6);
        const int length = be16(name, record + 8);
        const qsizetype at = strings + be16(name, record + 10);
        if (id != 6 || at + length > name.size())
            continue;
        if (platform == 3 || platform == 0) {
            QString text;
            for (int c = 0; c + 1 < length; c += 2)
                text.append(QChar(be16(name, at + c)));
            if (!text.isEmpty())
                return text;
        } else if (platform == 1 && mac.isEmpty()) {
            mac = QString::fromLatin1(name.constData() + at, length);
        }
    }
    return mac;
}

QString postScriptNameOf(const QRawFont &font)
{
    return font.isValid() ? nameTablePostScriptName(font.fontTable("name")) : QString();
}

/// Looks at every style of `family`, noting their PostScript names.
void scanFamily(const QString &family)
{
    if (g_familiesSeen.contains(family))
        return;
    g_familiesSeen.insert(family, true);
    for (const QString &style : QFontDatabase::styles(family)) {
        const QString name = postScriptNameOf(rawFont(family, style));
        if (name.isEmpty() || g_faces.contains(name))
            continue;
        g_faces.insert(name, Face{family, style, QFontDatabase::weight(family, style) >= QFont::DemiBold,
                                  QFontDatabase::italic(family, style)});
    }
}

QString squeezed(const QString &text)
{
    QString out;
    for (const QChar c : text) {
        if (c.isLetterOrNumber())
            out.append(c.toLower());
    }
    return out;
}

/// A font file (sfnt) of the tables given.
QByteArray sfnt(const QList<QPair<QByteArray, QByteArray>> &tables, bool cff)
{
    const int count = int(tables.size());
    int power = 1, log = 0;
    while (power * 2 <= count) {
        power *= 2;
        ++log;
    }
    QByteArray out;
    auto put32 = [&out](quint32 v) {
        char b[4];
        qToBigEndian(v, b);
        out.append(b, 4);
    };
    auto put16 = [&out](quint16 v) {
        char b[2];
        qToBigEndian(v, b);
        out.append(b, 2);
    };
    put32(cff ? 0x4F54544F : 0x00010000);
    put16(quint16(count));
    put16(quint16(power * 16));
    put16(quint16(log));
    put16(quint16(count * 16 - power * 16));
    quint32 offset = 12 + 16 * count;
    for (const auto &[tag, data] : tables) {
        QByteArray padded = data;
        padded.append(QByteArray((4 - padded.size() % 4) % 4, '\0'));
        quint32 sum = 0;
        for (qsizetype i = 0; i < padded.size(); i += 4)
            sum += qFromBigEndian<quint32>(padded.constData() + i);
        out.append(tag.leftJustified(4, ' ', true));
        put32(sum);
        put32(offset);
        put32(quint32(data.size()));
        offset += quint32(padded.size());
    }
    for (const auto &[tag, data] : tables) {
        out.append(data);
        out.append(QByteArray((4 - data.size() % 4) % 4, '\0'));
    }
    return out;
}

} // namespace

QStringList families()
{
    QStringList list;
    for (const QString &family : QFontDatabase::families()) {
        // The system's own (".SF NS"…), and fonts for symbols only.
        if (family.startsWith(QLatin1Char('.')) || QFontDatabase::isPrivateFamily(family))
            continue;
        list.append(family);
    }
    list.sort(Qt::CaseInsensitive);
    list.removeDuplicates();
    return list;
}

QString postScriptName(const QString &family, bool bold, bool italic)
{
    if (family.isEmpty())
        return {};
    const QStringList styles = QFontDatabase::styles(family);
    QString best;
    int bestScore = 0;
    for (const QString &style : styles) {
        const int weight = QFontDatabase::weight(family, style);
        const bool isBold = weight >= QFont::DemiBold;
        const int score = (isBold != bold) * 10000 + (QFontDatabase::italic(family, style) != italic) * 1000
            + std::abs(weight - (bold ? QFont::Bold : QFont::Normal));
        if (best.isEmpty() || score < bestScore) {
            best = style;
            bestScore = score;
        }
    }
    if (best.isEmpty())
        return {};
    const QString name = postScriptNameOf(rawFont(family, best));
    if (!name.isEmpty()) {
        std::lock_guard<std::recursive_mutex> lock(g_mutex);
        if (!g_faces.contains(name))
            g_faces.insert(name, Face{family, best, QFontDatabase::weight(family, best) >= QFont::DemiBold,
                                      QFontDatabase::italic(family, best)});
    }
    return name;
}

std::optional<Face> face(const QString &postScriptName)
{
    if (postScriptName.isEmpty())
        return std::nullopt;
    std::lock_guard<std::recursive_mutex> lock(g_mutex);
    auto found = g_faces.constFind(postScriptName);
    if (found != g_faces.constEnd())
        return *found;
    if (g_scanned)
        return std::nullopt;
    // Families whose name the PostScript name starts with first ("AvenirNext-Bold" is
    // Avenir Next's), then every family.
    const QString wanted = squeezed(postScriptName.section(QLatin1Char('-'), 0, 0));
    const QStringList all = QFontDatabase::families();
    for (const QString &family : all) {
        const QString name = squeezed(family);
        if (!name.isEmpty() && wanted.startsWith(name))
            scanFamily(family);
    }
    found = g_faces.constFind(postScriptName);
    if (found != g_faces.constEnd())
        return *found;
    for (const QString &family : all)
        scanFamily(family);
    g_scanned = true;
    found = g_faces.constFind(postScriptName);
    return found != g_faces.constEnd() ? std::optional<Face>(*found) : std::nullopt;
}

QByteArray fontData(const QString &postScriptName)
{
    const std::optional<Face> found = face(postScriptName);
    if (!found)
        return {};
    const QRawFont font = rawFont(found->family, found->style);
    if (!font.isValid())
        return {};
    // Fonts whose licence says they're not to be embedded ("restricted").
    const QByteArray os2 = font.fontTable("OS/2");
    if ((be16(os2, 8) & 0xF) == 0x2)
        return {};
    static const char *const tags[] = {"cmap", "head", "hhea", "hmtx", "maxp", "name", "OS/2", "post",
                                       "glyf", "loca", "CFF ", "CFF2", "cvt ", "fpgm", "prep", "gasp",
                                       "fvar", "gvar", "avar", "HVAR"};
    QList<QPair<QByteArray, QByteArray>> tables;
    for (const char *tag : tags) {
        const QByteArray data = font.fontTable(tag);
        if (!data.isEmpty())
            tables.append({QByteArray(tag), data});
    }
    std::sort(tables.begin(), tables.end(), [](const auto &a, const auto &b) { return a.first < b.first; });
    const auto has = [&tables](const char *tag) {
        return std::any_of(tables.cbegin(), tables.cend(), [tag](const auto &t) { return t.first == tag; });
    };
    if (!has("cmap") || !has("head") || !has("hmtx") || !(has("glyf") || has("CFF ") || has("CFF2")))
        return {};
    return sfnt(tables, !has("glyf"));
}

bool canEmbed(const QString &postScriptName)
{
    static QHash<QString, bool> known;
    {
        std::lock_guard<std::recursive_mutex> lock(g_mutex);
        const auto found = known.constFind(postScriptName);
        if (found != known.constEnd())
            return *found;
    }
    const bool can = !fontData(postScriptName).isEmpty();
    std::lock_guard<std::recursive_mutex> lock(g_mutex);
    known.insert(postScriptName, can);
    return can;
}

void install()
{
    static std::once_flag once;
    std::call_once(once, [] { MuDocument::setFontFinder([](const QString &name) { return fontData(name); }); });
}

}
