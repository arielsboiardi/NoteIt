// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QQuickImageProvider>

/// Lucide icons in any colour: `image://icon/<name>/<rrggbb or aarrggbb>`, drawn at the
/// requested size so they stay crisp on high-DPI screens.
class IconProvider : public QQuickImageProvider
{
public:
    IconProvider();
    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;
};
