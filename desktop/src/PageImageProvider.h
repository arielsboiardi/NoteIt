// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QQuickAsyncImageProvider>
#include <QThreadPool>

/// Draws pages on worker threads. URL: `image://pages/<docId>/<page index>`; the width
/// of the requested `sourceSize` sets the resolution.
class PageImageProvider : public QQuickAsyncImageProvider
{
public:
    PageImageProvider();
    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;

private:
    QThreadPool m_pool;
};
