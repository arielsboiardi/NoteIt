// SPDX-License-Identifier: GPL-3.0-or-later
#include "Platform.h"

#include <QDesktopServices>
#include <QDir>
#include <QFileInfo>
#include <QKeySequence>
#include <QProcess>
#include <QUrl>

bool Platform::isMac()
{
    // NOTEIT_PLATFORM=other makes a Mac build behave as on Windows and Linux (shortcuts,
    // the ≡ menu, the title bar), to try and test those paths on a Mac.
#ifdef Q_OS_MACOS
    static const bool mac = qEnvironmentVariable("NOTEIT_PLATFORM") != QLatin1String("other");
    return mac;
#else
    return false;
#endif
}

QString Platform::fileManagerName()
{
#if defined(Q_OS_MACOS)
    return QStringLiteral("Finder");
#elif defined(Q_OS_WIN)
    return QStringLiteral("Explorer");
#else
    return QStringLiteral("File Manager");
#endif
}

void Platform::revealInFileManager(const QString &path)
{
#if defined(Q_OS_MACOS)
    QProcess::startDetached(QStringLiteral("/usr/bin/open"), {QStringLiteral("-R"), path});
#elif defined(Q_OS_WIN)
    QProcess::startDetached(QStringLiteral("explorer.exe"),
                            {QStringLiteral("/select,"), QDir::toNativeSeparators(path)});
#else
    QDesktopServices::openUrl(QUrl::fromLocalFile(QFileInfo(path).absolutePath()));
#endif
}

QString Platform::encodePath(const QString &path)
{
    return QString::fromLatin1(QUrl::toPercentEncoding(path));
}

QString Platform::shortcutText(const QVariant &sequence)
{
    if (sequence.typeId() == QMetaType::QString)
        return QKeySequence(sequence.toString()).toString(QKeySequence::NativeText);
    if (sequence.typeId() == QMetaType::QKeySequence)
        return sequence.value<QKeySequence>().toString(QKeySequence::NativeText);
    bool isNumber = false;
    const int key = sequence.toInt(&isNumber);
    if (!isNumber || key == 0)
        return {};
    const QList<QKeySequence> bindings = QKeySequence::keyBindings(QKeySequence::StandardKey(key));
    return bindings.isEmpty() ? QString() : bindings.first().toString(QKeySequence::NativeText);
}
