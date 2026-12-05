// SPDX-License-Identifier: GPL-3.0-or-later
#include "TextLayout.h"

extern "C" {
#include <mupdf/fitz.h>
#include <mupdf/pdf.h>
#include <mupdf/ucdn.h>
}

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <map>
#include <mutex>

// Rules for the fz_try blocks below, as in MuDocument.cpp: only C calls inside them, no
// `return` from them, and fz_var on variables assigned inside. Every MuPDF error is caught
// here: nothing longjmps out of these functions.

namespace TextLayout {

namespace {

using Family = MuDocument::TextFamily;
using Align = MuDocument::TextAlign;

constexpr qreal kSlack = 2;      // beside the longest line of a growing box (TextBoxLayout.slack)
constexpr qreal kBottomInset = 3;

const char *const kNames[3][4] = {
    {"Helvetica", "Helvetica-Bold", "Helvetica-Oblique", "Helvetica-BoldOblique"},
    {"Times-Roman", "Times-Bold", "Times-Italic", "Times-BoldItalic"},
    {"Courier", "Courier-Bold", "Courier-Oblique", "Courier-BoldOblique"},
};
// MuPDF's short names for the same fonts, as MuPDF's own FreeText annotations use.
const char *const kShortNames[3][4] = {
    {"Helv", "HeBo", "HeOb", "HeBO"},
    {"TiRo", "TiBo", "TiIt", "TiBI"},
    {"Cour", "CoBo", "CoOb", "CoBO"},
};

int familyIndex(Family family) { return family == Family::Serif ? 1 : family == Family::Mono ? 2 : 0; }
int styleIndex(const Style &style) { return (style.bold ? 1 : 0) + (style.italic ? 2 : 0); }

/// Ascent and descent, as fractions of the size.
struct Metrics
{
    qreal ascent;
    qreal descent;
};

/// The Mac's Helvetica, Times and Courier (the same for their bold and italic), which
/// PDFKit measures lines with.
Metrics familyMetrics(Family family)
{
    switch (family) {
    case Family::Serif: return {0.75, 0.25};
    case Family::Mono: return {0.75390625, 0.24609375};
    case Family::Sans: break;
    }
    return {0.77001953125, 0.22998046875};
}

bool isEmoji(uint32_t c) { return c >= 0x1F000 && c < 0x1FB00; }

bool isCjk(uint32_t c, int script)
{
    switch (script) {
    case UCDN_SCRIPT_HAN:
    case UCDN_SCRIPT_HIRAGANA:
    case UCDN_SCRIPT_KATAKANA:
    case UCDN_SCRIPT_BOPOMOFO:
    case UCDN_SCRIPT_HANGUL:
        return true;
    default:
        break;
    }
    // CJK punctuation and full-width forms.
    return (c >= 0x3000 && c < 0x3040) || (c >= 0xFF00 && c < 0xFFF0);
}

/// The ascent and descent of the font the Mac draws a character with when the family
/// lacks it (Hiragino for Japanese…), if the family lacks it: a line with it is taller.
bool fallbackMetrics(uint32_t c, int script, Family family, Metrics *metrics)
{
    const bool serif = family == Family::Serif, mono = family == Family::Mono;
    if (isEmoji(c)) {
        *metrics = {1.0, 0.3125}; // Apple Color Emoji
        return true;
    }
    if (isCjk(c, script) && script != UCDN_SCRIPT_HANGUL) {
        *metrics = {0.88, 0.12}; // Hiragino Sans, Hiragino Mincho
        return true;
    }
    switch (script) {
    case UCDN_SCRIPT_HANGUL:
        *metrics = serif ? Metrics{0.869263, 0.318054} : Metrics{0.9, 0.3}; // AppleMyungjo, Apple SD Gothic Neo
        return true;
    case UCDN_SCRIPT_ARABIC:
        *metrics = mono ? Metrics{0.832520, 0.300293} : Metrics{0.895111, 0.330917}; // Courier New, Geeza Pro
        return true;
    case UCDN_SCRIPT_HEBREW:
        *metrics = mono ? Metrics{0.832520, 0.300293}
                 : serif ? Metrics{0.891113, 0.216309} : Metrics{0.966797, 0.210938}; // Times New Roman, Lucida Grande
        return true;
    case UCDN_SCRIPT_THAI:
        *metrics = mono ? Metrics{1.067139, 0.320953} : Metrics{1.081635, 0.228119}; // Ayuthaya, Thonburi
        return true;
    case UCDN_SCRIPT_DEVANAGARI:
        *metrics = {1.05, 0.35}; // Kohinoor Devanagari, ITF Devanagari
        return true;
    case UCDN_SCRIPT_ARMENIAN:
        *metrics = {1.069, 0.293}; // Noto Sans Armenian
        return true;
    case UCDN_SCRIPT_GREEK:
    case UCDN_SCRIPT_CYRILLIC:
    case UCDN_SCRIPT_GEORGIAN:
        // Helvetica and Times have them (Georgian: Helvetica's metrics); Courier falls back to Menlo.
        if (mono) {
            *metrics = {0.928223, 0.235840};
            return true;
        }
        return false;
    default:
        return false;
    }
}

qreal ceilAt(qreal fraction, qreal size)
{
    // As TextBoxLineMetrics: a hair under a whole point stays that point.
    return std::ceil(fraction * size - 0.001);
}

/// One character, placed.
struct Glyph
{
    uint32_t c = 0;
    int font = 0;     ///< as Run::font
    int code = 0;     ///< Windows-1252 byte, UTF-16 unit(s) or glyph number
    qreal advance = 0;
    bool space = false;
    bool cjk = false; ///< a line can break before or after it
    qreal ascent = 0;
    qreal descent = 0;
};

/// The fonts lay() measures and draws with.
struct Fonts
{
    fz_font *standard = nullptr;  ///< MuPDF's copy of the style's standard font
    fz_font *cjk = nullptr;       ///< for measuring CJK text, if MuPDF has one
    fz_font *custom = nullptr;    ///< the style's own font, if it's installed
    int cjkOrdering = -1;
};

std::string hex4(int value)
{
    char buffer[8];
    std::snprintf(buffer, sizeof buffer, "%04X", value & 0xFFFF);
    return buffer;
}

std::string number(qreal value)
{
    char buffer[32];
    std::snprintf(buffer, sizeof buffer, "%.3f", double(value));
    std::string s = buffer;
    while (!s.empty() && s.back() == '0')
        s.pop_back();
    if (!s.empty() && s.back() == '.')
        s.pop_back();
    return s == "-0" ? "0" : s;
}

std::mutex g_fontsMutex;
std::function<QByteArray(const QString &)> g_fontFinder;
/// Fonts found by PostScript name, kept for as long as the program runs; null: not
/// installed (looked for once).
std::map<QString, fz_font *> g_fonts;

/// The ascent and descent of the font a style draws its lines with.
Metrics styleMetrics(const Style &style)
{
    if (!style.fontName.isEmpty()) {
        fz_context *ctx = MuContext::forThisThread();
        if (fz_font *font = ctx ? customFont(ctx, style) : nullptr) {
            Metrics metrics = familyMetrics(style.family);
            fz_try(ctx)
            {
                metrics.ascent = fz_font_ascender(ctx, font);
                metrics.descent = -fz_font_descender(ctx, font);
            }
            fz_catch(ctx)
                metrics = familyMetrics(style.family);
            fz_drop_font(ctx, font);
            return metrics;
        }
    }
    return familyMetrics(style.family);
}

} // namespace

void setFontFinder(std::function<QByteArray(const QString &postScriptName)> finder)
{
    std::lock_guard<std::mutex> lock(g_fontsMutex);
    g_fontFinder = std::move(finder);
    // Looked for again with the new finder.
    for (auto it = g_fonts.begin(); it != g_fonts.end();) {
        if (!it->second)
            it = g_fonts.erase(it);
        else
            ++it;
    }
}

fz_font *customFont(fz_context *ctx, const Style &style)
{
    if (style.fontName.isEmpty())
        return nullptr;
    std::function<QByteArray(const QString &)> finder;
    {
        std::lock_guard<std::mutex> lock(g_fontsMutex);
        const auto found = g_fonts.find(style.fontName);
        if (found != g_fonts.end())
            return found->second ? fz_keep_font(ctx, found->second) : nullptr;
        finder = g_fontFinder;
    }
    if (!finder)
        return nullptr;
    const QByteArray data = finder(style.fontName);
    const QByteArray name = style.fontName.toUtf8();
    fz_font *font = nullptr;
    fz_buffer *buffer = nullptr;
    if (!data.isEmpty()) {
        fz_var(font);
        fz_var(buffer);
        fz_try(ctx)
        {
            buffer = fz_new_buffer_from_copied_data(ctx, reinterpret_cast<const unsigned char *>(data.constData()),
                                                    size_t(data.size()));
            font = fz_new_font_from_buffer(ctx, name.constData(), buffer, 0, 0);
        }
        fz_always(ctx)
            fz_drop_buffer(ctx, buffer);
        fz_catch(ctx)
            font = nullptr;
    }
    std::lock_guard<std::mutex> lock(g_fontsMutex);
    const auto [it, added] = g_fonts.emplace(style.fontName, font);
    if (!added) {
        // Found meanwhile on another thread.
        fz_drop_font(ctx, font);
        font = it->second;
    }
    return font ? fz_keep_font(ctx, font) : nullptr;
}

const char *fontName(const Style &style)
{
    return kNames[familyIndex(style.family)][styleIndex(style)];
}

void readFontName(const char *name, Style *style)
{
    const QString full = QString::fromUtf8(name ? name : "");
    for (int f = 0; f < 3; ++f) {
        for (int s = 0; s < 4; ++s) {
            if (full == QLatin1String(kNames[f][s]) || full == QLatin1String(kShortNames[f][s])) {
                style->family = f == 1 ? Family::Serif : f == 2 ? Family::Mono : Family::Sans;
                style->bold = s & 1;
                style->italic = s & 2;
                style->fontName.clear();
                return;
            }
        }
    }
    // By what its name says…
    const QString lower = full.toLower();
    if (lower.contains(QLatin1String("courier")) || lower.contains(QLatin1String("mono")))
        style->family = Family::Mono;
    else if (lower.contains(QLatin1String("times")) || lower.contains(QLatin1String("georgia"))
             || lower.contains(QLatin1String("garamond"))
             || (lower.contains(QLatin1String("serif")) && !lower.contains(QLatin1String("sans"))))
        style->family = Family::Serif;
    else
        style->family = Family::Sans;
    style->bold = lower.contains(QLatin1String("bold")) || lower.contains(QLatin1String("black"))
        || lower.contains(QLatin1String("heavy")) || lower.contains(QLatin1String("semibold"));
    style->italic = lower.contains(QLatin1String("italic")) || lower.contains(QLatin1String("oblique"));
    style->fontName = full;
    // …and a font that's installed by what it is (whether it's serif, MuPDF can't tell).
    fz_context *ctx = MuContext::forThisThread();
    Style probe;
    probe.fontName = full;
    if (fz_font *font = ctx ? customFont(ctx, probe) : nullptr) {
        fz_try(ctx)
        {
            style->bold = fz_font_is_bold(ctx, font);
            style->italic = fz_font_is_italic(ctx, font);
            if (fz_font_is_monospaced(ctx, font))
                style->family = Family::Mono;
        }
        fz_catch(ctx)
        {
        }
        fz_drop_font(ctx, font);
    }
}

QByteArray fileFontName(const Style &style)
{
    if (!style.fontName.isEmpty()) {
        // Installed: kept while it's as bold and slanted as the style.
        fz_context *ctx = MuContext::forThisThread();
        if (fz_font *font = ctx ? customFont(ctx, style) : nullptr) {
            bool same = false;
            fz_try(ctx)
                same = bool(fz_font_is_bold(ctx, font)) == style.bold
                    && bool(fz_font_is_italic(ctx, font)) == style.italic;
            fz_catch(ctx)
                same = false;
            fz_drop_font(ctx, font);
            return same ? style.fontName.toUtf8() : QByteArray(fontName(style));
        }
        Style read;
        readFontName(style.fontName.toUtf8().constData(), &read);
        if (read.family == style.family && read.bold == style.bold && read.italic == style.italic)
            return style.fontName.toUtf8();
    }
    return QByteArray(fontName(style));
}

qreal ascent(const Style &style) { return ceilAt(styleMetrics(style).ascent, style.size); }
qreal descent(const Style &style) { return ceilAt(styleMetrics(style).descent, style.size); }

void release(fz_context *ctx, Drawing *drawing)
{
    for (fz_font *font : drawing->fonts)
        fz_drop_font(ctx, font);
    drawing->fonts.clear();
    drawing->glyphs.clear();
}

void lay(fz_context *ctx, const QString &text, const Style &style, qreal width, Drawing *drawing)
{
    drawing->lines.clear();
    drawing->cjk = -1;
    release(ctx, drawing);
    const qreal size = style.size > 0 ? style.size : 14;
    const qreal baseAscent = ascent(style), baseDescent = descent(style);
    const QList<uint> codes = QString(text).replace(QLatin1String("\r\n"), QLatin1String("\n"))
                                  .replace(QLatin1Char('\r'), QLatin1Char('\n')).toUcs4();

    // One CJK character collection for the whole box: Japanese if it has kana, Korean if
    // it has Hangul, otherwise simplified Chinese.
    int ordering = -1;
    for (uint c : codes) {
        const int script = ucdn_get_script(c);
        if (script == UCDN_SCRIPT_HIRAGANA || script == UCDN_SCRIPT_KATAKANA) {
            ordering = FZ_ADOBE_JAPAN;
            break;
        }
        if (script == UCDN_SCRIPT_HANGUL)
            ordering = FZ_ADOBE_KOREA;
        else if (ordering < 0 && isCjk(c, script))
            ordering = FZ_ADOBE_GB;
    }

    Fonts fonts;
    // The box's own font, if it's installed: its characters are drawn in it, others as
    // in the standard font.
    fonts.custom = customFont(ctx, style);
    fz_var(fonts.standard);
    fz_var(fonts.cjk);
    fz_try(ctx)
        fonts.standard = fz_new_base14_font(ctx, fontName(style));
    fz_catch(ctx)
        fonts.standard = nullptr;
    if (ordering >= 0) {
        fz_try(ctx)
            fonts.cjk = fz_new_cjk_font(ctx, ordering);
        fz_catch(ctx)
            fonts.cjk = nullptr;
        drawing->cjk = ordering;
    }

    // Each character: its font, code and advance.
    std::vector<std::vector<Glyph>> paragraphs(1);
    for (uint c : codes) {
        if (c == '\n') {
            paragraphs.emplace_back();
            continue;
        }
        Glyph g;
        g.c = c;
        g.space = c == ' ' || c == '\t' || c == 0x3000;
        const int script = ucdn_get_script(c);
        g.cjk = isCjk(c, script);
        g.ascent = baseAscent;
        g.descent = baseDescent;
        Metrics fallback;
        if (fallbackMetrics(c, script, style.family, &fallback)) {
            g.ascent = std::max(g.ascent, ceilAt(fallback.ascent, size));
            g.descent = std::max(g.descent, ceilAt(fallback.descent, size));
        }
        const uint32_t drawn = c == '\t' ? ' ' : c;

        // In the box's own font, if it has the character.
        int customGid = 0;
        float customAdvance = 0;
        if (fonts.custom) {
            fz_var(customGid);
            fz_var(customAdvance);
            fz_try(ctx)
            {
                customGid = fz_encode_character(ctx, fonts.custom, int(drawn));
                if (customGid)
                    customAdvance = fz_advance_glyph(ctx, fonts.custom, customGid, 0);
            }
            fz_catch(ctx)
                customGid = 0;
        }
        if (customGid) {
            std::size_t index = 0;
            while (index < drawing->fonts.size() && drawing->fonts[index] != fonts.custom)
                ++index;
            if (index == drawing->fonts.size())
                drawing->fonts.push_back(fz_keep_font(ctx, fonts.custom));
            g.font = 2 + int(index);
            g.code = customGid;
            g.advance = customAdvance * size;
            // Not from a fallback font: as tall as the font's own lines.
            g.ascent = baseAscent;
            g.descent = baseDescent;
            paragraphs.back().push_back(g);
            continue;
        }

        const int ansi = drawn >= 32 ? fz_windows_1252_from_unicode(int(drawn)) : -1;

        int gid = 0;
        float advance = 0;
        fz_font *embedded = nullptr;
        bool failed = false;
        fz_var(gid);
        fz_var(advance);
        fz_var(embedded);
        fz_try(ctx)
        {
            if (ansi >= 0 && fonts.standard) {
                gid = fz_encode_character(ctx, fonts.standard, int(drawn));
                advance = fz_advance_glyph(ctx, fonts.standard, gid, 0);
            } else if (g.cjk) {
                if (fonts.cjk) {
                    gid = fz_encode_character(ctx, fonts.cjk, int(drawn));
                    advance = gid ? fz_advance_glyph(ctx, fonts.cjk, gid, 0) : 1;
                } else {
                    advance = 1;
                }
            } else if (fonts.standard) {
                // MuPDF's copy of the standard font has Greek, Cyrillic and more; other
                // scripts come from its fallback fonts.
                gid = fz_encode_character(ctx, fonts.standard, int(drawn));
                embedded = fonts.standard;
                if (gid == 0) {
                    fz_font *found = nullptr;
                    gid = fz_encode_character_with_fallback(ctx, fonts.standard, int(drawn), script,
                                                            FZ_LANG_UNSET, &found);
                    if (found)
                        embedded = found;
                }
                advance = fz_advance_glyph(ctx, embedded, gid, 0);
            }
        }
        fz_catch(ctx)
            failed = true;
        if (failed) {
            // Can't be measured: a space.
            g.font = 0;
            g.code = ' ';
            g.advance = size * 0.278;
        } else if (ansi >= 0 && fonts.standard) {
            g.font = 0;
            g.code = ansi;
            g.advance = advance * size;
        } else if (g.cjk) {
            g.font = 1;
            g.code = int(drawn);
            g.advance = advance * size;
        } else if (embedded) {
            std::size_t index = 0;
            while (index < drawing->fonts.size() && drawing->fonts[index] != embedded)
                ++index;
            if (index == drawing->fonts.size()) {
                // Kept for as long as the drawing (fz_keep_font can't fail).
                drawing->fonts.push_back(fz_keep_font(ctx, embedded));
            }
            g.font = 2 + int(index);
            g.code = gid;
            g.advance = advance * size;
        } else {
            g.font = 0;
            g.code = ' ';
            g.advance = size * 0.278;
        }
        paragraphs.back().push_back(g);
    }

    // Lines: a paragraph wrapped to the width, between words (or CJK characters); a word
    // wider than the line breaks where it must. Spaces at a line's end hang outside it.
    const qreal available = width > 0 ? std::max<qreal>(width - 2 * MuDocument::kTextSideInset, 1) : 0;
    std::vector<std::vector<Glyph>> lines;
    for (const std::vector<Glyph> &paragraph : paragraphs) {
        if (available <= 0 || paragraph.empty()) {
            lines.push_back(paragraph);
            continue;
        }
        std::size_t start = 0;
        while (start < paragraph.size()) {
            qreal used = 0;
            std::size_t end = start;
            std::size_t lastBreak = start; // where the line may end (exclusive)
            while (end < paragraph.size()) {
                const Glyph &g = paragraph[end];
                if (g.space) {
                    ++end;
                    lastBreak = end;
                    used += g.advance;
                    continue;
                }
                if (g.cjk && end > start)
                    lastBreak = end;
                if (end > start && used + g.advance > available + 0.001)
                    break;
                used += g.advance;
                ++end;
                if (g.cjk)
                    lastBreak = end;
            }
            if (end < paragraph.size() && lastBreak > start)
                end = lastBreak;
            if (end == start)
                end = start + 1;
            lines.emplace_back(paragraph.begin() + std::ptrdiff_t(start), paragraph.begin() + std::ptrdiff_t(end));
            start = end;
        }
    }

    qreal longest = 0, height = 0;
    for (const std::vector<Glyph> &glyphs : lines) {
        Line line;
        line.ascent = baseAscent;
        line.descent = baseDescent;
        qreal x = 0, visible = 0;
        for (const Glyph &g : glyphs) {
            line.ascent = std::max(line.ascent, g.ascent);
            line.descent = std::max(line.descent, g.descent);
            x += g.advance;
            if (!g.space)
                visible = x;
            if (line.runs.empty() || line.runs.back().font != g.font) {
                Run run;
                run.font = g.font;
                line.runs.push_back(run);
            }
            std::string &bytes = line.runs.back().bytes;
            if (g.font == 0) {
                const char ch = char(g.code);
                if (ch == '(' || ch == ')' || ch == '\\') {
                    bytes += '\\';
                    bytes += ch;
                } else if (g.code < 32 || g.code > 126) {
                    char octal[8];
                    std::snprintf(octal, sizeof octal, "\\%03o", g.code & 0xFF);
                    bytes += octal;
                } else {
                    bytes += ch;
                }
            } else if (g.font == 1) {
                // UTF-16.
                if (g.code > 0xFFFF) {
                    const int v = g.code - 0x10000;
                    bytes += hex4(0xD800 + (v >> 10)) + hex4(0xDC00 + (v & 0x3FF));
                } else {
                    bytes += hex4(g.code);
                }
            } else {
                bytes += hex4(g.code);
            }
        }
        line.width = visible;
        longest = std::max(longest, visible);
        height += line.ascent + line.descent;
        drawing->lines.push_back(line);
    }

    const bool empty = codes.isEmpty();
    drawing->width = width > 0 ? width
        : std::ceil(longest) + 2 * MuDocument::kTextSideInset + kSlack + (empty ? size : 0);
    drawing->height = MuDocument::kTextTopInset + std::max(std::ceil(height), baseAscent + baseDescent) + kBottomInset;

    // The glyphs drawn in each embedded font.
    drawing->glyphs.assign(drawing->fonts.size(), {});
    for (const std::vector<Glyph> &glyphs : lines)
        for (const Glyph &g : glyphs)
            if (g.font >= 2)
                drawing->glyphs[std::size_t(g.font - 2)].emplace(g.code, g.c);

    fz_drop_font(ctx, fonts.standard);
    fz_drop_font(ctx, fonts.cjk);
    fz_drop_font(ctx, fonts.custom);
}

std::string toUnicode(const Drawing &drawing, std::size_t font)
{
    std::string out = "/CIDInit /ProcSet findresource begin\n12 dict begin\nbegincmap\n"
                      "/CIDSystemInfo <</Registry (Adobe) /Ordering (UCS) /Supplement 0>> def\n"
                      "/CMapName /Adobe-Identity-UCS def\n/CMapType 2 def\n"
                      "1 begincodespacerange\n<0000> <FFFF>\nendcodespacerange\n";
    if (font < drawing.glyphs.size()) {
        const std::map<int, uint32_t> &glyphs = drawing.glyphs[font];
        // At most 100 to a block.
        auto it = glyphs.cbegin();
        while (it != glyphs.cend()) {
            std::string block;
            int count = 0;
            for (; it != glyphs.cend() && count < 100; ++it, ++count) {
                char line[40];
                const uint32_t c = it->second;
                if (c >= 0x10000)
                    std::snprintf(line, sizeof line, "<%04X> <%04X%04X>\n", it->first,
                                  unsigned(0xD800 + ((c - 0x10000) >> 10)), unsigned(0xDC00 + ((c - 0x10000) & 0x3FF)));
                else
                    std::snprintf(line, sizeof line, "<%04X> <%04X>\n", it->first, unsigned(c));
                block += line;
            }
            out += std::to_string(count) + " beginbfchar\n" + block + "endbfchar\n";
        }
    }
    out += "endcmap\nCMapName currentdict /CMap defineresource pop\nend\nend\n";
    return out;
}

std::string content(const Drawing &drawing, const Style &style)
{
    std::string out;
    const QColor background = style.background.toRgb();
    if (style.background.isValid()) {
        out += number(background.redF()) + ' ' + number(background.greenF()) + ' ' + number(background.blueF())
            + " rg 0 0 " + number(drawing.width) + ' ' + number(drawing.height) + " re f\n";
    }
    const QColor colour = (style.color.isValid() ? style.color : QColor(Qt::black)).toRgb();
    out += "BT\n" + number(colour.redF()) + ' ' + number(colour.greenF()) + ' ' + number(colour.blueF()) + " rg\n";
    const qreal available = drawing.width - 2 * MuDocument::kTextSideInset;
    qreal top = MuDocument::kTextTopInset;
    const qreal size = style.size > 0 ? style.size : 14;
    for (const Line &line : drawing.lines) {
        const qreal baseline = drawing.height - top - line.ascent;
        qreal x = MuDocument::kTextSideInset;
        if (style.align == MuDocument::TextAlign::Center)
            x += (available - line.width) / 2;
        else if (style.align == MuDocument::TextAlign::Right)
            x += available - line.width;
        bool first = true;
        for (const Run &run : line.runs) {
            const std::string font = run.font == 0 ? "/F" : run.font == 1 ? "/CJK" : "/E" + std::to_string(run.font - 2);
            out += font + ' ' + number(size) + " Tf ";
            if (first) {
                out += "1 0 0 1 " + number(x) + ' ' + number(baseline) + " Tm ";
                first = false;
            }
            out += run.font == 0 ? '(' + run.bytes + ") Tj\n" : '<' + run.bytes + "> Tj\n";
        }
        top += line.ascent + line.descent;
    }
    out += "ET\n";
    return out;
}

} // namespace TextLayout
