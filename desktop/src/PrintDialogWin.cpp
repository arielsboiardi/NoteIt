// SPDX-License-Identifier: GPL-3.0-or-later
// Windows: the system's print dialog (PrintDlgEx) with an "Annotations" tab holding the
// "Print annotations" checkbox. Qt's QPrintDialog shows the same dialog but takes no tabs.
#include "Printing.h"

#include <QFileDialog>
#include <QGuiApplication>
#include <QPrinter>
#include <QWindow>

#include <QtPrintSupport/private/qprintengine_win_p.h>

#include <windows.h>
#include <commdlg.h>
#include <prsht.h>

#include <iterator>
#include <string>
#include <vector>

namespace Printing {

namespace {

constexpr WORD kCheckboxId = 100;

/// The tab's dialog template, made in memory: one checkbox, in the dialog font.
std::vector<WORD> pageTemplate(const QString &label)
{
    std::vector<WORD> t;
    const auto dword = [&](DWORD value) {
        t.push_back(LOWORD(value));
        t.push_back(HIWORD(value));
    };
    const auto text = [&](const QString &string) {
        for (const QChar c : string)
            t.push_back(c.unicode());
        t.push_back(0);
    };
    const short width = 200, height = 60;

    // DLGTEMPLATE
    dword(WS_CHILD | DS_CONTROL | DS_SETFONT | DS_3DLOOK);
    dword(0);    // extended style
    t.push_back(1); // one control
    t.push_back(0); // x
    t.push_back(0); // y
    t.push_back(WORD(width));
    t.push_back(WORD(height));
    t.push_back(0); // no menu
    t.push_back(0); // the standard dialog class
    t.push_back(0); // no title
    t.push_back(8); // font size
    text(QStringLiteral("MS Shell Dlg"));

    // DLGITEMTEMPLATE, on a 4-byte boundary.
    if (t.size() % 2)
        t.push_back(0);
    dword(WS_CHILD | WS_VISIBLE | WS_TABSTOP | BS_AUTOCHECKBOX);
    dword(0);
    t.push_back(7);
    t.push_back(7);
    t.push_back(WORD(width - 14));
    t.push_back(10);
    t.push_back(kCheckboxId);
    t.push_back(0xFFFF); // a predefined class:
    t.push_back(0x0080); // button
    text(label);
    t.push_back(0); // no creation data
    return t;
}

/// The tab: keeps the checkbox's state in the bool its page was given.
INT_PTR CALLBACK pageProc(HWND page, UINT message, WPARAM wParam, LPARAM lParam)
{
    switch (message) {
    case WM_INITDIALOG: {
        auto *value = reinterpret_cast<bool *>(reinterpret_cast<PROPSHEETPAGEW *>(lParam)->lParam);
        SetWindowLongPtrW(page, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(value));
        CheckDlgButton(page, kCheckboxId, *value ? BST_CHECKED : BST_UNCHECKED);
        return TRUE;
    }
    case WM_COMMAND:
        if (LOWORD(wParam) == kCheckboxId && HIWORD(wParam) == BN_CLICKED) {
            if (auto *value = reinterpret_cast<bool *>(GetWindowLongPtrW(page, GWLP_USERDATA)))
                *value = IsDlgButtonChecked(page, kCheckboxId) == BST_CHECKED;
            return TRUE;
        }
        break;
    }
    return FALSE;
}

HWND ownerWindow()
{
    QWindow *window = QGuiApplication::focusWindow();
    if (!window) {
        for (QWindow *candidate : QGuiApplication::topLevelWindows())
            if (candidate->isVisible()) {
                window = candidate;
                break;
            }
    }
    return window ? reinterpret_cast<HWND>(window->winId()) : nullptr;
}

}

bool ask(QPrinter &printer, int pageCount, Choice *choice)
{
    bool annotations = choice->annotations;
    const std::vector<WORD> resource = pageTemplate(QObject::tr("Print annotations"));
    const std::wstring title = QObject::tr("Annotations").toStdWString();

    PROPSHEETPAGEW page = {};
    page.dwSize = sizeof(page);
    page.dwFlags = PSP_DLGINDIRECT | PSP_USETITLE;
    page.hInstance = GetModuleHandleW(nullptr);
    page.pResource = reinterpret_cast<LPCDLGTEMPLATEW>(resource.data());
    page.pfnDlgProc = pageProc;
    page.pszTitle = title.c_str();
    page.lParam = reinterpret_cast<LPARAM>(&annotations);
    // The dialog destroys it.
    HPROPSHEETPAGE pageHandle = CreatePropertySheetPageW(&page);

    PRINTPAGERANGE ranges[32] = {};
    ranges[0] = { 1, DWORD(pageCount) };

    PRINTDLGEXW dialog = {};
    dialog.lStructSize = sizeof(dialog);
    dialog.hwndOwner = ownerWindow();
    dialog.Flags = PD_ALLPAGES | PD_NOSELECTION | PD_NOCURRENTPAGE | PD_HIDEPRINTTOFILE
                 | PD_USEDEVMODECOPIESANDCOLLATE;
    dialog.nPageRanges = 1;
    dialog.nMaxPageRanges = DWORD(std::size(ranges));
    dialog.lpPageRanges = ranges;
    dialog.nMinPage = 1;
    dialog.nMaxPage = DWORD(pageCount);
    dialog.nCopies = 1;
    dialog.nStartPage = START_PAGE_GENERAL;
    dialog.nPropertyPages = pageHandle ? 1 : 0;
    dialog.lphPropertyPages = pageHandle ? &pageHandle : nullptr;

    const HRESULT result = PrintDlgExW(&dialog);
    if (FAILED(result) || dialog.dwResultAction != PD_RESULT_PRINT) {
        if (dialog.hDevMode)
            GlobalFree(dialog.hDevMode);
        if (dialog.hDevNames)
            GlobalFree(dialog.hDevNames);
        return false;
    }

    // The chosen printer and its settings (paper, copies, two-sided…). The engine keeps
    // the settings' memory.
    QString printerName;
    if (dialog.hDevNames) {
        if (auto *names = static_cast<DEVNAMES *>(GlobalLock(dialog.hDevNames))) {
            printerName = QString::fromWCharArray(reinterpret_cast<const wchar_t *>(names) + names->wDeviceOffset);
            GlobalUnlock(dialog.hDevNames);
        }
    }
    // (With no printer installed Qt has no Windows engine, and there is nothing to print to.)
    if (printer.outputFormat() != QPrinter::NativeFormat) {
        GlobalFree(dialog.hDevMode);
        GlobalFree(dialog.hDevNames);
        return false;
    }
    static_cast<QWin32PrintEngine *>(printer.printEngine())
        ->setGlobalDevMode(dialog.hDevNames, dialog.hDevMode);
    if (dialog.hDevNames)
        GlobalFree(dialog.hDevNames);

    choice->annotations = annotations;
    choice->pages.clear();
    choice->allPages = !(dialog.Flags & PD_PAGENUMS);
    if (!choice->allPages) {
        for (DWORD i = 0; i < dialog.nPageRanges; ++i)
            for (DWORD p = ranges[i].nFromPage; p <= ranges[i].nToPage; ++p)
                if (p >= 1 && p <= DWORD(pageCount))
                    choice->pages << int(p) - 1;
    }
    if (choice->allPages || choice->pages.isEmpty()) {
        choice->allPages = true;
        choice->pages.clear();
        for (int p = 0; p < pageCount; ++p)
            choice->pages << p;
    }

    // "Microsoft Print to PDF" would get the pages as images: write the PDF ourselves
    // instead, which keeps the text as text.
    if (printerName == QLatin1String("Microsoft Print to PDF")) {
        const QString path = QFileDialog::getSaveFileName(
            nullptr, QObject::tr("Save as PDF"), printer.docName() + QStringLiteral(".pdf"),
            QObject::tr("PDF documents (*.pdf)"));
        if (path.isEmpty())
            return false;
        printer.setOutputFormat(QPrinter::PdfFormat);
        printer.setOutputFileName(path);
    }
    return true;
}

}
