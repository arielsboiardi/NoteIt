// SPDX-License-Identifier: GPL-3.0-or-later
#include "FileThumbnailProvider.h"

#include "engine/MuDocument.h"

#include <QImage>
#include <QRunnable>
#include <QUrl>

#include <algorithm>

namespace {

class ThumbnailResponse : public QQuickImageResponse, public QRunnable
{
public:
    ThumbnailResponse(QString path, QSize requestedSize)
        : m_path(std::move(path)), m_requestedSize(requestedSize)
    {
        setAutoDelete(false);
    }

    void run() override
    {
        QString error;
        if (const auto doc = MuDocument::open(m_path, &error); doc && !doc->needsPassword() && doc->pageCount() > 0) {
            const QSizeF points = doc->pageSize(0);
            const QSize box = m_requestedSize.isValid() && !m_requestedSize.isEmpty() ? m_requestedSize : QSize(320, 420);
            const double scale = std::min(box.width() / points.width(), box.height() / points.height());
            m_image = doc->render(0, scale, &m_error);
        } else {
            m_error = error.isEmpty() ? QStringLiteral("No thumbnail") : error;
        }
        QMetaObject::invokeMethod(this, &QQuickImageResponse::finished, Qt::QueuedConnection);
    }

    QQuickTextureFactory *textureFactory() const override
    {
        return QQuickTextureFactory::textureFactoryForImage(m_image);
    }

    QString errorString() const override { return m_error; }

private:
    const QString m_path;
    const QSize m_requestedSize;
    QImage m_image;
    QString m_error;
};

} // namespace

FileThumbnailProvider::FileThumbnailProvider()
{
    m_pool.setMaxThreadCount(2);
}

QQuickImageResponse *FileThumbnailProvider::requestImageResponse(const QString &id, const QSize &requestedSize)
{
    auto *response = new ThumbnailResponse(QUrl::fromPercentEncoding(id.toUtf8()), requestedSize);
    m_pool.start(response);
    return response;
}
