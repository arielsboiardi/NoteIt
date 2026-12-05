// SPDX-License-Identifier: GPL-3.0-or-later
#include "TextLayout.h"

extern "C" {
#include <mupdf/fitz.h>
#include <mupdf/pdf.h>
#include <mupdf/ucdn.h>
}

#include <cmath>
#include <cstdio>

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

} // namespace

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
}

QByteArray fileFontName(const Style &style)
{
    if (!style.fontName.isEmpty()) {
        Style read;
        readFontName(style.fontName.toUtf8().constData(), &read);
        if (read.family == style.family && read.bold == style.bold && read.italic == style.italic)
            return style.fontName.toUtf8();
    }
    return QByteArray(fontName(style));
}

qreal ascent(const Style &style) { return ceilAt(familyMetrics(style.family).ascent, style.size); }
qreal descent(const Style &style) { return ceilAt(familyMetrics(style.family).descent, style.size); }

void release(fz_context *ctx, Drawing *drawing)
{
    for (fz_font *font : drawing->fonts)
        fz_drop_font(ctx, font);
    drawing->fonts.clear();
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

    fz_drop_font(ctx, fonts.standard);
    fz_drop_font(ctx, fonts.cjk);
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
