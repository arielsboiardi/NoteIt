// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "MuDocument.h"

#include <functional>
#include <map>
#include <string>
#include <vector>

extern "C" {
typedef struct fz_context fz_context;
typedef struct fz_font fz_font;
}

/// How a text box's text is laid out and drawn, as the Apple app (PDFKit) does it, so a
/// box looks and measures the same in both apps (see TextBox.swift there):
///
/// - The text is 2 pt in from the sides and 3 pt down from the top, with 3 pt below.
/// - Each line is as tall as the font's ascent and descent at its size, each rounded up
///   to a whole point, and its baseline is the rounded-up ascent below the line's top.
///   Ascent and descent are those of the Mac's fonts, which PDFKit measures with. A line
///   with Chinese, Japanese or Korean text is as tall as the font the Mac falls back to.
/// - A box that grows with its text is as wide as its longest line, plus 2 pt to spare;
///   a box with a width wraps its text to it, between words (or between CJK characters).
///
/// A box in a font of its own (`fontName`, a PostScript name), when that font is found
/// (see setFontFinder), is measured and drawn in it, embedded: its lines as tall as its
/// ascent and descent. Otherwise, the text is drawn in the standard PDF font of its
/// family and style (Helvetica-Bold…), by name, as every reader has those. Text those fonts can't encode (Greek, Cyrillic,
/// most accented Latin letters outside Windows-1252) is drawn with MuPDF's copy of the
/// same font embedded, other scripts with MuPDF's fallback fonts, and CJK text with a
/// standard CJK font by name (not embedded), as MuPDF's own FreeText drawing does.
namespace TextLayout {

using Style = MuDocument::TextStyle;

/// The PostScript name of the style's standard font, e.g. "Times-BoldItalic".
const char *fontName(const Style &style);
/// The name written to the file: the style's own font name if it still stands for the
/// style's family, bold and italic, otherwise the standard font's.
QByteArray fileFontName(const Style &style);
/// The family, bold and italic a font name stands for (PostScript names and MuPDF's short
/// names like "HeBo"; anything else by what its name says, Helvetica if nothing), and
/// `style->fontName` set to it if it isn't a standard font's.
void readFontName(const char *name, Style *style);

/// How fonts are found by PostScript name: the data of a font file holding that one font,
/// or nothing. Without one, fonts of their own are drawn in the standard fonts.
void setFontFinder(std::function<QByteArray(const QString &postScriptName)> finder);
/// The font `style.fontName` names, if it's found: kept (drop it), or null.
fz_font *customFont(fz_context *ctx, const Style &style);

qreal ascent(const Style &style);
qreal descent(const Style &style);
inline qreal lineHeight(const Style &style) { return ascent(style) + descent(style); }

/// One stretch of a line drawn in one font.
struct Run
{
    /// 0: the style's standard font (`bytes` are Windows-1252); 1: the CJK font (UTF-16
    /// code units, hex); 2 and up: fonts[font - 2], embedded (glyph numbers, hex).
    int font = 0;
    std::string bytes; ///< ready to go between ( ) or < >
};

struct Line
{
    std::vector<Run> runs;
    qreal width = 0;   ///< for aligning it: without spaces at its end
    qreal ascent = 0;
    qreal descent = 0;
};

struct Drawing
{
    std::vector<Line> lines;
    qreal width = 0;
    qreal height = 0;
    /// The CJK font's character collection (FZ_ADOBE_…), or -1 if there's no CJK text.
    int cjk = -1;
    /// Embedded fonts, kept: release with release().
    std::vector<fz_font *> fonts;
    /// The glyphs drawn in each of `fonts` and the characters they're for, for embedding
    /// only those and saying what text they are.
    std::vector<std::map<int, uint32_t>> glyphs;
};

/// Lays out `text` (lines separated by "\n") in `style`: wrapped to `width`, or with
/// `width` 0 on lines of their own, the box as wide as the longest. MuPDF errors are
/// caught here: a character that can't be measured counts as a space.
void lay(fz_context *ctx, const QString &text, const Style &style, qreal width, Drawing *drawing);
/// Drops the drawing's fonts.
void release(fz_context *ctx, Drawing *drawing);

/// The drawing as a content stream for a form the size of the box (origin bottom-left):
/// the background, if any, then the text. Fonts are named /F (the standard font), /CJK
/// and /E0, /E1… (drawing.fonts).
std::string content(const Drawing &drawing, const Style &style);
/// The ToUnicode CMap of embedded font `font` (glyph numbers to the characters drawn).
std::string toUnicode(const Drawing &drawing, std::size_t font);

}
