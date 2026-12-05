// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QPointer>
#include <QQuickTextDocument>
#include <QtQml/qqmlregistration.h>

/// Gives every line of a TextEdit's text the same height, in pixels, as a text box's
/// lines have when the page is drawn (QML's TextEdit has no line height of its own).
///
/// Lines typed later take it from the line they start from, so it's set once: when the
/// text or the height changes (call apply() after setting the text). Setting it clears
/// the editor's own undo steps, as they would undo it too.
class FixedLineHeight : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QQuickTextDocument *document READ document WRITE setDocument NOTIFY documentChanged)
    Q_PROPERTY(qreal lineHeight READ lineHeight WRITE setLineHeight NOTIFY lineHeightChanged)
    /// The first line's baseline, from the top of the text as laid out: to put it where
    /// the box draws it.
    Q_PROPERTY(qreal baseline READ baseline NOTIFY baselineChanged)

public:
    using QObject::QObject;

    QQuickTextDocument *document() const { return m_document; }
    void setDocument(QQuickTextDocument *document);
    qreal lineHeight() const { return m_lineHeight; }
    void setLineHeight(qreal height);
    qreal baseline() const { return m_baseline; }

    Q_INVOKABLE void apply();

signals:
    void documentChanged();
    void lineHeightChanged();
    void baselineChanged();

private:
    void measure();

    QPointer<QQuickTextDocument> m_document;
    QMetaObject::Connection m_laidOut;
    qreal m_lineHeight = 0;
    qreal m_baseline = 0;
};
