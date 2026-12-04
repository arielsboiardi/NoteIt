// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import NoteIt

ApplicationWindow {
    id: window

    /// Set from the command line.
    property url initialFile

    readonly property DocumentPane currentPane: workspace.currentIndex >= 0
        ? panes.itemAt(workspace.currentIndex) : null

    width: 1200
    height: 800
    minimumWidth: 860
    minimumHeight: 520
    visible: true
    color: Theme.canvas
    title: workspace.currentDocument ? workspace.currentDocument.fileName : "NoteIt"
    // On macOS the tabs share the title bar, beside the window buttons.
    // Elsewhere WindowFrame takes over the title bar, or, trying that on a Mac, the window
    // is frameless.
    flags: Platform.isMac ? (Qt.Window | Qt.ExpandedClientAreaHint | Qt.NoTitleBarBackgroundHint)
         : Qt.platform.os === "osx" ? (Qt.Window | Qt.FramelessWindowHint) : Qt.Window

    // Windows and Linux: the tab bar replaces the system's title bar.
    WindowFrame { id: windowFrame }

    Workspace {
        id: workspace
        onOpenFailed: (title, message) => {
            errorDialog.title = title
            errorDialog.text = message
            errorDialog.open()
        }
    }

    function openFile() { openDialog.open() }

    Repeater {
        id: panes
        model: workspace
        DocumentPane {
            required property int index
            width: window.width
            height: window.height
            topInset: tabBar.height
            visible: index === workspace.currentIndex
        }
    }

    HomeView {
        id: home
        anchors.fill: parent
        anchors.topMargin: tabBar.height
        visible: workspace.currentIndex === -1
        workspace: workspace
        onOpenRequested: window.openFile()
        onVisibleChanged: if (visible) focusSearch()
    }

    TabBar {
        id: tabBar
        objectName: "tabBar"
        width: parent.width
        workspace: workspace
        leadingInset: Platform.isMac ? 84 : 8
        showsMenuButton: !Platform.isMac && !AppSettings.showsMenuBar
        showsMenuBar: !Platform.isMac && AppSettings.showsMenuBar
        frame: windowFrame
        // The page overview and a document still opening sit on the plain canvas.
        readonly property bool onPages: window.currentPane !== null && window.currentPane.ready
                                        && !window.currentPane.overviewVisible
        documentFill: onPages ? Theme.documentCanvas : Theme.canvas
        documentForeground: onPages ? Theme.documentText : Theme.text
        onOpenRequested: window.openFile()
        onMenuRequested: item => window.showAppMenu(item)
        onCloseRequested: index => window.closeTab(index)
    }

    DropArea {
        anchors.fill: parent
        onDropped: drop => {
            if (!drop.hasUrls)
                return
            for (const url of drop.urls)
                workspace.open(url)
        }
    }

    FileDialog {
        id: openDialog
        title: qsTr("Open PDF")
        nameFilters: [qsTr("PDF documents (*.pdf)"), qsTr("All files (*)")]
        fileMode: FileDialog.OpenFiles
        onAccepted: {
            for (const file of selectedFiles)
                workspace.open(file)
        }
    }

    DocumentInfoWindow {
        id: documentInfo
        objectName: "documentInfo"
        transientParent: window
        document: workspace.currentDocument
    }
    function showDocumentInfo() {
        documentInfo.show()
        documentInfo.raise()
        documentInfo.requestActivate()
    }

    MessageDialog {
        id: errorDialog
        buttons: MessageDialog.Ok
    }

    // ---- Saving -------------------------------------------------------------------
    // Without autosave, changes wait for Save; closing a tab or quitting asks about them
    // with the system's own dialog. Signed files always ask: saving breaks the signatures.

    /// Whether closing `doc` must ask first (otherwise it saves on its own, or has nothing).
    function needsAsking(doc) {
        return doc !== null && doc.modified
            && (!doc.autosave || doc.protectsSignatures || doc.changedOnDisk)
    }

    function closeTab(index) {
        const doc = workspace.documentAt(index)
        if (!needsAsking(doc))
            return workspace.close(index)
        workspace.currentIndex = index
        askToSave(doc, () => workspace.close(workspace.indexOfDocument(doc)), () => {})
    }

    /// Asks Save / Don't Save / Cancel about `doc`; `proceed` runs unless cancelled
    /// (or the save failed).
    function askToSave(doc, proceed, cancelled) {
        saveDialog.document = doc
        saveDialog.proceed = proceed
        saveDialog.cancelled = cancelled
        saveDialog.open()
    }

    /// File ▸ Save. A signed file asks first.
    function saveDocument(doc) {
        if (!doc || !doc.modified)
            return
        if (!doc.protectsSignatures)
            return doc.save()
        signedSaveDialog.document = doc
        signedSaveDialog.open()
    }

    MessageDialog {
        id: saveDialog
        objectName: "saveDialog"
        property PdfDocument document
        property var proceed
        property var cancelled
        text: document ? qsTr("Do you want to save the changes you made to “%1”?").arg(document.fileName) : ""
        informativeText: document && document.protectsSignatures
            ? qsTr("This document is digitally signed. Saving changes makes its signatures invalid.")
            : qsTr("Your changes will be lost if you don't save them.")
        buttons: MessageDialog.Save | MessageDialog.Discard | MessageDialog.Cancel
        onButtonClicked: (button, role) => {
            const proceed = saveDialog.proceed, cancelled = saveDialog.cancelled
            if (button === MessageDialog.Save) {
                if (!saveDialog.document.save())
                    return cancelled()
            } else if (button !== MessageDialog.Discard) {
                return cancelled()
            }
            proceed()
        }
    }

    MessageDialog {
        id: signedSaveDialog
        property PdfDocument document
        text: document ? qsTr("Save changes to “%1”?").arg(document.fileName) : ""
        informativeText: qsTr("This document is digitally signed. Saving changes makes its signatures invalid, so they aren't saved automatically.")
        buttons: MessageDialog.Save | MessageDialog.Cancel
        onButtonClicked: button => {
            if (button === MessageDialog.Save)
                signedSaveDialog.document.save()
        }
    }

    /// Set once every unsaved document has been asked about, so the window may close.
    property bool closeConfirmed: false

    // Quitting or closing the window: asks about each document with unsaved changes in
    // turn; Cancel on any of them keeps the window open.
    onClosing: close => {
        if (closeConfirmed)
            return
        const pending = []
        for (let i = 0; i < workspace.count; ++i) {
            const doc = workspace.documentAt(i)
            if (needsAsking(doc))
                pending.push(doc)
        }
        if (pending.length === 0)
            return
        close.accepted = false
        const askNext = () => {
            const doc = pending.shift()
            if (!doc) {
                closeConfirmed = true
                window.close()
                return
            }
            workspace.currentIndex = workspace.indexOfDocument(doc)
            askToSave(doc, askNext, () => {})
        }
        askNext()
    }

    // ---- Commands -----------------------------------------------------------------
    readonly property bool hasDocument: currentPane !== null && currentPane.ready

    AppActions {
        id: actions
        objectName: "actions"
        window: window
        workspace: workspace
    }
    AppMenus {
        id: appMenus
        actions: actions
        workspace: workspace
    }

    // macOS: the menu bar. Elsewhere: the ≡ menu at the end of the tab bar, or, with
    // Show Menu Bar, a menu bar above the tabs. That one has its own copy of the menus
    // (same actions): Qt's menus don't move cleanly from one to the other.
    menuBar: Platform.isMac ? macMenuBar : null
    MenuBar { id: macMenuBar; visible: Platform.isMac }
    Menu { id: appMenu }
    AppMenus {
        id: barMenus
        actions: actions
        workspace: workspace
    }
    ToolTipStyle {}

    Component.onCompleted: {
        windowFrame.setup(window, tabBar)
        for (const menu of appMenus.menus)
            (Platform.isMac ? macMenuBar : appMenu).addMenu(menu)
        if (!Platform.isMac)
            for (const menu of barMenus.menus)
                tabBar.menuBar.addMenu(menu)
        workspace.restoreSession()
        if (initialFile.toString() !== "")
            workspace.open(initialFile)
    }
    function showAppMenu(item) { appMenu.popup(item, 0, item.height + 4) }

    // Shortcuts that aren't menu commands.
    Shortcut {
        sequence: "Ctrl+="
        enabled: window.hasDocument
        onActivated: window.currentPane.view.zoomBy(1.25)
    }
    // Esc hides the loupe first (as in the Apple app), then clears the text selection.
    // The page overview handles its own Esc.
    Shortcut {
        sequence: "Esc"
        enabled: window.hasDocument && (window.currentPane.loupeVisible
                 || (window.currentPane.view.selection.hasSelection && !window.currentPane.overviewVisible))
        onActivated: {
            if (window.currentPane.loupeVisible)
                window.currentPane.loupeVisible = false
            else
                window.currentPane.view.selection.clear()
        }
    }
}
