// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QString>

class QImage;

/// Recolours rendered pages for reading: dark, night, sepia and solarized styles, the
/// counterpart of PageAppearanceFilters.swift.
///
/// Each style maps black (text) to an ink colour and white (paper) to a paper colour,
/// channel by channel in linear light, so figures and highlights keep their colours
/// roughly instead of being flattened to two tones. Dark styles first invert brightness
/// and turn hues half a turn, so yellow stays yellow.
namespace PageAppearance {

/// Names as stored in the settings: "normal", "dark", "night", "sepia",
/// "solarizedLight", "solarizedDark". Unknown names leave the image as it is.
void apply(QImage &image, const QString &appearance);

} // namespace PageAppearance
