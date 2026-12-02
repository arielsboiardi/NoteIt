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
    flags: Platform.isMac ? (Qt.Window | Qt.ExpandedClientAreaHint | Qt.NoTitleBarBackgroundHint) : Qt.Window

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
        width: parent.width
        workspace: workspace
        leadingInset: Platform.isMac ? 84 : 8
        showsMenuButton: !Platform.isMac
        onOpenRequested: window.openFile()
        onMenuRequested: item => window.showAppMenu(item)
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

    // macOS: the menu bar. Elsewhere: the ≡ menu at the end of the tab bar.
    menuBar: Platform.isMac ? macMenuBar : null
    MenuBar { id: macMenuBar; visible: Platform.isMac }
    Menu { id: appMenu }
    Component.onCompleted: {
        const target = Platform.isMac ? macMenuBar : appMenu
        for (const menu of appMenus.menus)
            target.addMenu(menu)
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
