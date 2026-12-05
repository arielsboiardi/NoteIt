// SPDX-License-Identifier: GPL-3.0-or-later
#include "FixedLineHeight.h"

#include <QAbstractTextDocumentLayout>
#include <QTextBlock>
#include <QTextLayout>
#include <QTextBlockFormat>
#include <QTextCursor>
#include <QTextDocument>

void FixedLineHeight::setDocument(QQuickTextDocument *document)
{
    if (m_document == document)
        return;
    m_document = document;
    QObject::disconnect(m_laidOut);
    if (QTextDocument *text = document ? document->textDocument() : nullptr)
        m_laidOut = connect(text->documentLayout(), &QAbstractTextDocumentLayout::update, this, &FixedLineHeight::measure);
    emit documentChanged();
    apply();
}

void FixedLineHeight::measure()
{
    QTextDocument *text = m_document ? m_document->textDocument() : nullptr;
    const QTextLayout *layout = text ? text->begin().layout() : nullptr;
    if (!layout || layout->lineCount() == 0)
        return;
    const QTextLine line = layout->lineAt(0);
    const qreal baseline = layout->position().y() + line.y() + line.ascent();
    if (qFuzzyCompare(baseline, m_baseline))
        return;
    m_baseline = baseline;
    emit baselineChanged();
}

void FixedLineHeight::setLineHeight(qreal height)
{
    if (qFuzzyCompare(m_lineHeight, height))
        return;
    m_lineHeight = height;
    emit lineHeightChanged();
    apply();
}

void FixedLineHeight::apply()
{
    QTextDocument *text = m_document ? m_document->textDocument() : nullptr;
    if (!text || m_lineHeight <= 0)
        return;
    bool changed = false;
    for (QTextBlock block = text->begin(); block.isValid(); block = block.next()) {
        QTextBlockFormat format = block.blockFormat();
        if (format.lineHeightType() == QTextBlockFormat::FixedHeight
                && qFuzzyCompare(format.lineHeight(), m_lineHeight))
            continue;
        format.setLineHeight(m_lineHeight, QTextBlockFormat::FixedHeight);
        QTextCursor(block).setBlockFormat(format);
        changed = true;
    }
    if (changed)
        text->clearUndoRedoStacks();
    measure();
}
