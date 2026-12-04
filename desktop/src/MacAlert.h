// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QString>
#include <QStringList>

/// The system's own alert on macOS (NSAlert), as the Apple app shows.
namespace MacAlert {
/// Shows the alert until a button is clicked and returns its index (0 is the first,
/// the default button). `commandDIndex` gets ⌘D (Don't Save), or none if -1.
int run(const QString &message, const QString &informativeText, const QStringList &buttons,
        bool warning, int commandDIndex);
}
