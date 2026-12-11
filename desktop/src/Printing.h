// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QList>
#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class MuDocument;
class QPrinter;

namespace Printing {

/// Draws `pages` (0-based) on `printer`: each page turned to suit the paper, scaled down
/// to fit its printable area (never up) and centred. `annotations: false` prints the
/// pages without them.
bool printPages(const MuDocument &document, QPrinter &printer, const QList<int> &pages,
                QString *error, bool annotations = true);

}

/// The installed printers, for File ▸ Print's dialog (PrintDialog.qml), which is the
/// app's own on every system: the system's dialogs take no "Print annotations" option
/// (Windows 11's newer one drops the tab the older one took).
class Printers : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    using QObject::QObject;

    /// The printers' names, as the system lists them. Leaves out "Microsoft Print to
    /// PDF", which would print the pages as images: the dialog's "Save as PDF" writes
    /// the PDF itself, the text kept as text.
    Q_INVOKABLE static QStringList names();
    /// The system's default printer, "" if there's none.
    Q_INVOKABLE static QString defaultName();
    /// What the dialog offers for one printer: { papers: [paper names], paper: the
    /// printer's default paper, duplex: whether it prints on both sides }.
    Q_INVOKABLE static QVariantMap details(const QString &name);
};
