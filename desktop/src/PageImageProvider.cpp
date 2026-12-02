// SPDX-License-Identifier: GPL-3.0-or-later
#include "PageImageProvider.h"

#include "DocumentRegistry.h"
#include "PageAppearance.h"
#include "engine/MuDocument.h"

#include <QImage>
#include <QRectF>
#include <QPointer>
#include <QRunnable>

#include <algorithm>
#include <atomic>

namespace {

/// Larger images exceed the texture size limit of many GPUs. Deep zoom needs tiles
/// (a later step); until then very large pages are drawn at this size and scaled up.
constexpr int kMaxPixels = 8192;

class PageResponse : public QQuickImageResponse, public QRunnable
{
public:
    PageResponse(int docId, int page, QString appearance, QRectF clip, QSize requestedSize)
        : m_docId(docId), m_page(page), m_appearance(std::move(appearance)), m_clip(clip),
          m_requestedSize(requestedSize)
    {
        setAutoDelete(false);
    }

    void run() override
    {
        if (!m_cancelled.load())
            render();
        // finished() must be emitted from the response's own thread.
        QMetaObject::invokeMethod(this, &QQuickImageResponse::finished, Qt::QueuedConnection);
    }

    void cancel() override { m_cancelled.store(true); }

    QQuickTextureFactory *textureFactory() const override
    {
        return QQuickTextureFactory::textureFactoryForImage(m_image);
    }

    QString errorString() const override { return m_error; }

private:
    void render()
    {
        const auto doc = DocumentRegistry::get(m_docId);
        if (!doc) {
            m_error = QStringLiteral("The document was closed.");
            return;
        }
        const QSizeF points = doc->pageSize(m_page);
        if (points.isEmpty()) {
            m_error = QStringLiteral("No such page.");
            return;
        }
        // With a clip, the requested width is the clip's.
        const qreal width = m_clip.isEmpty() ? points.width() : m_clip.width();
        double scale = m_requestedSize.width() > 0 ? m_requestedSize.width() / width : 1.0;
        scale = std::min(scale, kMaxPixels / std::max(points.width(), points.height()));
        m_image = doc->render(m_page, scale, &m_error);
        if (!m_clip.isEmpty() && !m_image.isNull()) {
            const QRect pixels = QRectF(m_clip.topLeft() * scale, m_clip.size() * scale).toAlignedRect();
            m_image = m_image.copy(pixels.intersected(m_image.rect()));
        }
        if (!m_cancelled.load())
            PageAppearance::apply(m_image, m_appearance);
    }

    const int m_docId;
    const int m_page;
    const QString m_appearance;
    const QRectF m_clip;
    const QSize m_requestedSize;
    std::atomic_bool m_cancelled{false};
    QImage m_image;
    QString m_error;
};

} // namespace

PageImageProvider::PageImageProvider()
{
    m_pool.setMaxThreadCount(std::max(2, QThread::idealThreadCount() - 1));
}

QQuickImageResponse *PageImageProvider::requestImageResponse(const QString &id, const QSize &requestedSize)
{
    // id: "<docId>/<page>[/<appearance>[/<revision>]]", optionally followed by "?…":
    // "?clip=x,y,w,h" draws only that part of the page (in points). The revision, and
    // anything else after "?", only make a distinct cache key.
    const QString path = id.section(QLatin1Char('?'), 0, 0);
    const QString query = id.section(QLatin1Char('?'), 1);
    QRectF clip;
    if (query.startsWith(QLatin1String("clip="))) {
        const QStringList parts = query.mid(5).split(QLatin1Char(','));
        if (parts.size() == 4)
            clip = QRectF(parts[0].toDouble(), parts[1].toDouble(), parts[2].toDouble(), parts[3].toDouble());
    }
    const int docId = path.section(QLatin1Char('/'), 0, 0).toInt();
    const int page = path.section(QLatin1Char('/'), 1, 1).toInt();
    const QString appearance = path.section(QLatin1Char('/'), 2, 2);

    auto *response = new PageResponse(docId, page, appearance, clip, requestedSize);
    m_pool.start(response);
    return response;
}
