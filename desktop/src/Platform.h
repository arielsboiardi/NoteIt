// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QUrl>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

/// Small helpers that differ between operating systems.
class Platform : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    /// True on macOS, where shortcuts use ⌘ and ⌃ and the tabs share the title bar.
    Q_PROPERTY(bool isMac READ isMac CONSTANT)
    /// "Finder" on macOS, "Explorer" on Windows, "File Manager" elsewhere.
    Q_PROPERTY(QString fileManagerName READ fileManagerName CONSTANT)
    /// The style of the window buttons: "mac" (the system's, beside the tabs),
    /// "windows" or "linux" (drawn by the app at the end of the tab bar).
    Q_PROPERTY(QString windowButtons READ windowButtons CONSTANT)
    /// Whether alert() shows the system's own alert (macOS). Elsewhere the app draws its
    /// own (AlertDialog.qml), which looks the same on Windows and Linux.
    Q_PROPERTY(bool nativeAlerts READ nativeAlerts CONSTANT)

public:
    using QObject::QObject;

    static bool isMac();
    static QString fileManagerName();
    static QString windowButtons();
    static bool nativeAlerts();
    /// Lets "application/pdf" on the clipboard reach other apps as a PDF (macOS: as
    /// com.adobe.pdf, what Preview and the Apple app copy pages as). Call before using it.
    static void usePdfClipboard();

    /// Shows the system's alert and returns the index of the button clicked (0: the first,
    /// the default). `commandDIndex` gets ⌘D (Don't Save). -1 without nativeAlerts.
    Q_INVOKABLE static int alert(const QString &message, const QString &informativeText,
                                 const QStringList &buttons, bool warning = false,
                                 int commandDIndex = -1);

    /// Opens the folder containing `path` in the file manager, selecting the file where
    /// the system supports it.
    Q_INVOKABLE static void revealInFileManager(const QString &path);
    /// A shortcut as the system shows it, e.g. "⌃⌘S" on macOS, "Ctrl+Shift+S" elsewhere.
    /// Takes a string ("Ctrl+W") or a QKeySequence::StandardKey.
    Q_INVOKABLE static QString shortcutText(const QVariant &sequence);
    /// Percent-encodes a path for use in an image:// URL.
    Q_INVOKABLE static QString encodePath(const QString &path);
    /// A file URL for a local path.
    Q_INVOKABLE static QUrl fileUrl(const QString &path) { return QUrl::fromLocalFile(path); }
};
