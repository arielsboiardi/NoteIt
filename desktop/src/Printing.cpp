// SPDX-License-Identifier: GPL-3.0-or-later
#include "Printing.h"

#include "engine/MuDocument.h"

#include <QCheckBox>
#include <QPainter>
#include <QPrintDialog>
#include <QPrinter>
#include <QVBoxLayout>

#include <algorithm>

namespace Printing {

#ifndef Q_OS_WIN
bool ask(QPrinter &printer, int pageCount, Choice *choice)
{
    QPrintDialog dialog(&printer);
    dialog.setMinMax(1, pageCount);

    // Made after the dialog, so it goes first: whether or not the dialog took it.
    QWidget options;
    options.setWindowTitle(QObject::tr("Annotations"));
    auto *layout = new QVBoxLayout(&options);
    auto *checkbox = new QCheckBox(QObject::tr("Print annotations"));
    checkbox->setChecked(choice->annotations);
    layout->addWidget(checkbox);
    auto *margin = new QCheckBox(QObject::tr("Notes in margin"));
    margin->setToolTip(QObject::tr("Each page on a wider page, with its annotations and edits written out beside it"));
    margin->setChecked(choice->notesInMargin);
    margin->setEnabled(choice->annotations);
    QObject::connect(checkbox, &QCheckBox::toggled, margin, &QCheckBox::setEnabled);
    layout->addWidget(margin);
    layout->addStretch();
    dialog.setOptionTabs({ &options });

    if (dialog.exec() != QDialog::Accepted)
        return false;
    choice->annotations = checkbox->isChecked();
    choice->notesInMargin = margin->isChecked();

    choice->pages.clear();
    choice->allPages = printer.printRange() != QPrinter::PageRange;
    if (!choice->allPages) {
        // "1-3, 5", or From and To.
        const QList<QPageRanges::Range> ranges = printer.pageRanges().toRangeList();
        if (ranges.isEmpty()) {
            for (int page = printer.fromPage(); page <= printer.toPage(); ++page)
                if (page >= 1 && page <= pageCount)
                    choice->pages << page - 1;
        } else {
            for (const auto &range : ranges)
                for (int page = range.from; page <= range.to; ++page)
                    if (page >= 1 && page <= pageCount)
                        choice->pages << page - 1;
        }
    }
    if (choice->allPages || choice->pages.isEmpty()) {
        choice->allPages = true;
        choice->pages.clear();
        for (int page = 0; page < pageCount; ++page)
            choice->pages << page;
    }
    return true;
}
#endif

bool printPages(const MuDocument &document, QPrinter &printer, const QList<int> &pages,
                QString *error, bool annotations)
{
    QPainter painter;
    if (!painter.begin(&printer)) {
        *error = QStringLiteral("The printer couldn't be started.");
        return false;
    }
    painter.setRenderHint(QPainter::SmoothPixmapTransform);

    // The pages are images: at most 300 pixels per inch, which prints sharply.
    const qreal deviceScale = printer.resolution() / 72.0; // device pixels per point
    const qreal maxImageScale = 300.0 / 72.0;

    bool first = true;
    for (const int index : pages) {
        if (!first && !printer.newPage()) {
            *error = QStringLiteral("The printer stopped.");
            return false;
        }
        first = false;
        const QSizeF page = document.pageSize(index); // points
        const QSizeF area(painter.device()->width(), painter.device()->height());
        if (page.isEmpty() || area.isEmpty())
            continue;
        // A landscape page on portrait paper (or the other way round) is turned.
        const bool turned = (page.width() > page.height()) != (area.width() > area.height());
        const QSizeF shown = turned ? page.transposed() : page;
        const qreal scale = std::min({ area.width() / shown.width(), area.height() / shown.height(),
                                       deviceScale });

        const QImage image = document.render(index, std::min(scale, maxImageScale), error, annotations);
        if (image.isNull())
            return false;

        painter.save();
        painter.translate(area.width() / 2, area.height() / 2);
        if (turned)
            painter.rotate(90);
        const QSizeF size = page * scale;
        painter.drawImage(QRectF(QPointF(-size.width() / 2, -size.height() / 2), size), image);
        painter.restore();
    }
    return painter.end();
}

}
