// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QByteArray>
#include <QString>
#include <QStringList>

#include <optional>

/// The fonts installed on the system, for text boxes in a font of their own: listed by
/// family, named by PostScript name in the file (as the Apple app names them), and their
/// data read through Qt for the engine to measure, draw and embed them with.
namespace SystemFonts {

/// One installed font: a family's style ("Avenir Next", "Demi Bold").
struct Face
{
    QString family;
    QString style;
    bool bold = false;
    bool italic = false;
};

/// The families shown in the font list, sorted (the system's own hidden ones left out).
QStringList families();

/// The PostScript name of the family's style nearest to bold and italic, or "" if the
/// family isn't installed.
QString postScriptName(const QString &family, bool bold, bool italic);

/// The installed font with this PostScript name, if there is one.
std::optional<Face> face(const QString &postScriptName);

/// The data of a font file holding just that font (TrueType or OpenType), or nothing if
/// it isn't installed or its licence doesn't allow embedding it.
QByteArray fontData(const QString &postScriptName);

/// Whether fontData has data for this font (looked at once).
bool canEmbed(const QString &postScriptName);

/// Lets the engine find installed fonts (MuDocument::setFontFinder). Once is enough.
void install();

}
