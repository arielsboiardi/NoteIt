// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "engine/MuDocument.h"

#include <QHash>
#include <QObject>
#include <QQmlEngine>
#include <QQuickImageProvider>
#include <QVariantList>

#include <optional>

/// The user's signatures and stamps, kept for reuse, and the pictures of the standard
/// stamps. Each one is named by a choice string: "standard:Approved", "signature:<id>",
/// "text:<id>", "image:<id>", or "mark:Check" and "mark:Cross" (the Fill & Sign marks).
/// Colours are names ("black", "navy", "blue", "red", "green") or "#rrggbb".
///
/// Stamps are drawn as the Apple app draws them (see Stamps.swift there): a rounded
/// frame round bold text, or the picture or signature filling the box. Text is kept as
/// outlines, so no font goes in the file. Signatures are kept in Signatures.json, text and
/// image stamps in Stamps.json and their pictures in Stamps/, in the app's data folder.
class StampLibrary : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    /// [{ id, title }]: "signature:…" choices.
    Q_PROPERTY(QVariantList signatures READ signatures NOTIFY changed)
    /// [{ id, title }]: "text:…" choices.
    Q_PROPERTY(QVariantList stamps READ stamps NOTIFY changed)
    /// [{ id, title }]: "image:…" choices, for the Image tool.
    Q_PROPERTY(QVariantList images READ images NOTIFY changed)
    /// [{ id, title }]: "standard:…" choices.
    Q_PROPERTY(QVariantList standardStamps READ standardStamps CONSTANT)
    /// Installed handwriting fonts for typed signatures (an italic serif if none).
    Q_PROPERTY(QStringList signatureFonts READ signatureFonts CONSTANT)
    /// Grows with every change, for image URLs.
    Q_PROPERTY(int revision READ revision NOTIFY changed)

public:
    static StampLibrary *instance();
    static StampLibrary *create(QQmlEngine *, QJSEngine *);

    QVariantList signatures() const;
    QVariantList stamps() const;
    QVariantList images() const;
    QVariantList standardStamps() const;
    QStringList signatureFonts() const;
    int revision() const { return m_revision; }

    /// Strokes drawn in a box `size` big (points, y down); colour by name ("black",
    /// "navy", "blue"…). Returns the new choice, or "" when there is nothing to keep.
    Q_INVOKABLE QString addDrawnSignature(const QVariantList &strokes, QSizeF size, const QString &color);
    Q_INVOKABLE QString addTypedSignature(const QString &text, const QString &family, const QString &color);
    /// A signature from a file: a picture becomes ink in the signature's colour (what is
    /// darker than the paper); PDF and SVG stay vectors in their own colours. Returns
    /// { art, width, height, vector } to preview with artPreview() and keep with
    /// addArtSignature() (or drop with discardArt()); empty when it can't be read.
    Q_INVOKABLE QVariantMap readSignatureFile(const QUrl &url);
    Q_INVOKABLE QString addArtSignature(const QVariantMap &art, const QString &color);
    Q_INVOKABLE void discardArt(const QVariantMap &art);
    /// A choice that shows read art in `color`, for image://stamps/ previews.
    Q_INVOKABLE QString artPreview(const QVariantMap &art, const QString &color) const;
    /// The choice that shows a text stamp not saved yet, for the dialog's preview.
    Q_INVOKABLE QString textStampPreview(const QString &text, const QString &color, bool dated) const;
    Q_INVOKABLE QString addTextStamp(const QString &text, const QString &color, bool dated);
    /// A copy of the picture is kept; "" when it can't be read.
    Q_INVOKABLE QString addImageStamp(const QUrl &url);
    Q_INVOKABLE void remove(const QString &choice);
    Q_INVOKABLE bool exists(const QString &choice) const;
    /// The size a choice is placed at by default, in points.
    Q_INVOKABLE QSizeF naturalSize(const QString &choice) const;

    /// What a choice draws. A dated text stamp shows the time it is asked for.
    std::optional<MuDocument::StampDrawing> drawing(const QString &choice) const;
    /// A choice's picture, `height` pixels tall.
    QImage preview(const QString &choice, int height) const;
    /// Paints a drawing filling `rect` (it keeps its proportions).
    static void paint(QPainter &painter, const MuDocument::StampDrawing &drawing, const QRectF &rect);

    /// Where the library is kept (for tests).
    static QString folder();

signals:
    void changed();

private:
    explicit StampLibrary(QObject *parent = nullptr);
    void load();
    void save() const;
    QString add(QVariantMap entry, bool signature);
    QVariantList entries(const QString &type) const;

    QList<QVariantMap> m_signatures;
    QList<QVariantMap> m_stamps;
    int m_revision = 0;
};

/// "image://stamps/<choice>": a choice's picture, for menus.
class StampImageProvider : public QQuickImageProvider
{
public:
    StampImageProvider() : QQuickImageProvider(QQuickImageProvider::Image) {}
    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;
};
