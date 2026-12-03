// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls.Basic
import NoteIt

// All pages in a grid: click to select (Ctrl/⌘-click adds, Shift-click extends),
// double-click or Enter to open one; rotate or delete the selected pages from the header,
// a page's context menu, or Delete. The header is an island the grid scrolls under.
FocusScope {
    id: overview

    required property PdfDocument document
    required property DocumentView view
    /// Floating chrome above (tab bar and toolbar); the grid scrolls up underneath it.
    property real topInset: 0

    /// Selected page indices, kept sorted.
    property var selection: []
    property int anchorPage: -1

    signal closeRequested()

    function isSelected(page) { return selection.indexOf(page) >= 0 }

    function click(page, modifiers) {
        if (modifiers & Qt.ControlModifier) {
            selection = isSelected(page) ? selection.filter(p => p !== page)
                                         : selection.concat([page]).sort((a, b) => a - b)
            anchorPage = page
        } else if ((modifiers & Qt.ShiftModifier) && anchorPage >= 0) {
            const pages = []
            for (let p = Math.min(anchorPage, page); p <= Math.max(anchorPage, page); ++p)
                pages.push(p)
            selection = pages
        } else {
            selection = [page]
            anchorPage = page
        }
        grid.currentIndex = page
    }

    /// Whether pages can be changed (PDFs, not other formats).
    readonly property bool canEdit: document.canAnnotate

    /// The pages a context-menu action applies to: the selection, if `page` is in it.
    function targets(page) { return isSelected(page) ? selection : [page] }

    function rotate(pages, degrees) {
        if (canEdit && pages.length > 0)
            document.rotatePages(pages, degrees)
    }

    function remove(pages) {
        if (!canEdit || pages.length === 0 || pages.length >= document.pageCount)
            return
        const first = Math.min.apply(null, pages)
        if (document.deletePages(pages)) {
            // The page that took the first one's place, or the new last one.
            const page = Math.min(first, document.pageCount - 1)
            selection = [page]
            anchorPage = page
            grid.currentIndex = page
        }
    }

    function open(page) {
        closeRequested()
        Qt.callLater(view.goTo, page)
    }

    onVisibleChanged: {
        if (!visible)
            return
        // Start with the page being read selected and in view.
        selection = [view.currentPage]
        anchorPage = view.currentPage
        grid.currentIndex = view.currentPage
        grid.positionViewAtIndex(view.currentPage, GridView.Contain)
        grid.forceActiveFocus()
    }
    onDocumentChanged: selection = []
    Connections {
        target: overview.document
        function onLayoutChanged() {
            overview.selection = overview.selection.filter(p => p < overview.document.pageCount)
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.canvas
    }

    GridView {
        id: grid

        readonly property real padding: 28
        readonly property int columns: Math.max(1, Math.floor((width - 2 * padding + 28) / (150 + 28)))

        anchors.fill: parent
        anchors.topMargin: overview.topInset
        topMargin: header.height + 12 + padding / 2
        leftMargin: padding
        rightMargin: padding
        bottomMargin: padding
        clip: true
        focus: true
        model: overview.document.status === PdfDocument.Ready ? overview.document.pageCount : 0
        cellWidth: Math.floor((width - 2 * padding) / columns)
        cellHeight: Math.min(170, cellWidth - 28) * 1.4 + 8 + 6 + 16 + 28
        boundsBehavior: Flickable.StopAtBounds
        keyNavigationEnabled: true
        highlightFollowsCurrentItem: false
        ScrollBar.vertical: ScrollBar {}

        // Clicking between pages clears the selection.
        TapHandler { onTapped: overview.selection = [] }

        delegate: Item {
            id: cell
            required property int index
            width: grid.cellWidth
            height: grid.cellHeight

            PageThumbnail {
                anchors.horizontalCenter: parent.horizontalCenter
                document: overview.document
                page: cell.index
                thumbWidth: Math.min(170, grid.cellWidth - 28)
                selected: overview.isSelected(cell.index)

                TapHandler {
                    acceptedButtons: Qt.LeftButton
                    onTapped: (point, button) => overview.click(cell.index, point.modifiers)
                    onDoubleTapped: overview.open(cell.index)
                }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: {
                        if (!overview.isSelected(cell.index))
                            overview.click(cell.index, Qt.NoModifier)
                        cellMenu.popup()
                    }
                }
                Menu {
                    id: cellMenu
                    MenuItem { text: qsTr("Open Page"); onTriggered: overview.open(cell.index) }
                    MenuSeparator { visible: overview.canEdit }
                    MenuItem {
                        text: qsTr("Rotate Left")
                        visible: overview.canEdit
                        onTriggered: overview.rotate(overview.targets(cell.index), -90)
                    }
                    MenuItem {
                        text: qsTr("Rotate Right")
                        visible: overview.canEdit
                        onTriggered: overview.rotate(overview.targets(cell.index), 90)
                    }
                    MenuSeparator { visible: overview.canEdit }
                    MenuItem {
                        text: overview.targets(cell.index).length > 1 ? qsTr("Delete Pages") : qsTr("Delete Page")
                        visible: overview.canEdit
                        enabled: overview.targets(cell.index).length < overview.document.pageCount
                        onTriggered: overview.remove(overview.targets(cell.index))
                    }
                }
            }
        }

        // Arrow keys move the selection; Enter opens it; Esc closes the overview.
        onCurrentIndexChanged: {
            if (activeFocus && currentIndex >= 0 && !overview.isSelected(currentIndex)) {
                overview.selection = [currentIndex]
                overview.anchorPage = currentIndex
            }
        }
        Keys.onReturnPressed: if (overview.selection.length > 0) overview.open(overview.selection[0])
        Keys.onEnterPressed: if (overview.selection.length > 0) overview.open(overview.selection[0])
        Keys.onEscapePressed: overview.closeRequested()
        Keys.onDeletePressed: overview.remove(overview.selection)
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Backspace) {
                overview.remove(overview.selection)
                event.accepted = true
            }
        }
    }

    Island {
        id: header
        x: Theme.islandMargin
        y: overview.topInset
        width: parent.width - 2 * Theme.islandMargin
        height: 46
        padding: 10

        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: header.width - 2 * header.padding - pageActions.width - doneButton.width - 4
            leftPadding: 4
            text: overview.selection.length === 0
                ? qsTr("%n page(s)", "", overview.document.pageCount)
                : qsTr("%1 of %2 selected").arg(overview.selection.length).arg(overview.document.pageCount)
            font.pixelSize: Theme.smallFontSize
            color: Theme.secondaryText
        }
        Row {
            id: pageActions
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4
            visible: overview.canEdit
            width: visible ? implicitWidth : 0

            ChromeButton {
                objectName: "rotateLeft"
                iconName: "rotate-ccw"
                text: qsTr("Rotate Left")
                enabled: overview.selection.length > 0
                onClicked: overview.rotate(overview.selection, -90)
            }
            ChromeButton {
                objectName: "rotateRight"
                iconName: "rotate-cw"
                text: qsTr("Rotate Right")
                enabled: overview.selection.length > 0
                onClicked: overview.rotate(overview.selection, 90)
            }
            ChromeButton {
                objectName: "deletePages"
                iconName: "trash-2"
                text: qsTr("Delete")
                tip: qsTr("Delete the selected pages")
                enabled: overview.selection.length > 0 && overview.selection.length < overview.document.pageCount
                onClicked: overview.remove(overview.selection)
            }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 13
                height: 16
                color: "transparent"
                Rectangle { anchors.centerIn: parent; width: 1; height: 16; color: Theme.separator }
            }
        }
        ChromeButton {
            id: doneButton
            text: qsTr("Done")
            active: true
            tip: qsTr("Back to the pages (Esc)")
            onClicked: overview.closeRequested()
        }
    }
}
