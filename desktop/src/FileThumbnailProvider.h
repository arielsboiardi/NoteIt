// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QQuickAsyncImageProvider>
#include <QThreadPool>

/// First-page thumbnails of files that may not be open, for the Home screen:
/// `image://filethumb/<percent-encoded path>`. Password-protected files have none.
class FileThumbnailProvider : public QQuickAsyncImageProvider
{
public:
    FileThumbnailProvider();
    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;

private:
    QThreadPool m_pool;
};
