// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QList>
#include <QString>

class MuDocument;
class QPrinter;

namespace Printing {

/// What the user chose in the print dialog besides the printer's own settings.
struct Choice {
    /// The "Print annotations" checkbox.
    bool annotations = true;
    /// The "Notes in margin" checkbox: each page printed beside a margin where its
    /// annotations are written out (see AnnotationExport.h). Only with annotations.
    bool notesInMargin = false;
    /// The pages to print, 0-based, in order.
    QList<int> pages;
    /// Every page, so printing to a PDF file can write a flattened copy.
    bool allPages = true;
};

/// The system's print dialog for a document of `pageCount` pages, with "Print
/// annotations" and "Notes in margin" checkboxes (`choice` holds their starting state).
/// Fills in `printer` and `choice`; false if the user cancelled.
///
/// Windows: the system's own dialog (PrintDlgEx), with the checkbox on an "Annotations"
/// tab. Elsewhere: Qt's dialog, with the checkbox as an option tab. On macOS Qt shows the
/// system's panel, which takes no tabs: the checkbox is missing there (the Mac app has its
/// own).
bool ask(QPrinter &printer, int pageCount, Choice *choice);

/// Draws `pages` (0-based) on `printer`: each page turned to suit the paper, scaled down
/// to fit its printable area (never up) and centred. `annotations: false` prints the
/// pages without them.
bool printPages(const MuDocument &document, QPrinter &printer, const QList<int> &pages,
                QString *error, bool annotations = true);

}
