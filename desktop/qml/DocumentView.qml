// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects
import NoteIt

// Continuous vertical scrolling through the pages, with zoom.
//
// Each page shows a small, cached preview at once and a sharp render on top when it's
// ready. The sharp render follows the zoom after a short pause, so a pinch doesn't start
// a new render on every step.
//
// Pointer, with the hand tool: over text, dragging selects (double-click a word,
// triple-click a line, Shift-click extends) when `handSelectsText` is on; anywhere else
// dragging moves the pages. With the other tools, dragging over text selects it and
// elsewhere does nothing.
ListView {
    id: view

    required property PdfDocument document
    readonly property TextSelection selection: TextSelection { document: view.document }
    property real zoom: 1.0
    /// The zoom the sharp renders are drawn at; trails `zoom` while it is changing.
    property real renderZoom: zoom
    readonly property real minZoom: 0.25
    readonly property real maxZoom: 6.0
    /// Space kept clear above the first page for the tab bar and floating toolbar.
    property real chromeInset: 0
    /// Space kept clear on the left for the sidebar; pages centre in the rest.
    property real leftInset: 0
    /// "hand", "select" or an annotation tool.
    property string tool: "hand"
    property bool handSelectsText: true
    readonly property bool handTool: tool === "hand"

    // ---- Layout ---------------------------------------------------------------
    // The list's rows hold one page, or two side by side. With the cover layout the first
    // page sits alone on the right, so spreads pair up like a printed book.

    /// "single", "twoUp" or "twoUpCover". Set this; `layout` follows, keeping the page
    /// being read in view.
    property string requestedLayout: "single"
    property string layout: "single"
    onRequestedLayoutChanged: {
        const page = currentPageFallback
        layout = requestedLayout
        Qt.callLater(goTo, page)
    }
    Component.onCompleted: layout = requestedLayout
    readonly property int columns: layout === "single" ? 1 : 2
    readonly property int coverOffset: layout === "twoUpCover" ? 1 : 0
    readonly property int pageCount: document.status === PdfDocument.Ready ? document.pageCount : 0
    /// Between the two pages of a spread.
    readonly property real gutter: Theme.pageSpacing

    function rowOf(page) { return Math.floor((page + coverOffset) / columns) }

    /// The pages of a row, each with its column (0 left, 1 right).
    function pagesInRow(row) {
        const pages = []
        for (let column = 0; column < columns; ++column) {
            const page = row * columns + column - coverOffset
            if (page >= 0 && page < pageCount)
                pages.push({ page: page, column: column })
        }
        return pages
    }

    /// Left edge of a page in its row.
    function pageX(page, column) {
        const width = document.pageSize(page).width * zoom
        const available = contentWidth - leftInset
        if (columns === 1)
            return leftInset + Math.max(Theme.islandMargin, (available - width) / 2)
        const columnWidth = document.maxPageWidth * zoom
        const spread = 2 * columnWidth + gutter
        const centre = leftInset + Math.max(Theme.islandMargin, (available - spread) / 2) + columnWidth + gutter / 2
        return column === 0 ? centre - gutter / 2 - width : centre + gutter / 2
    }

    /// The page at the middle of the view (the left one of a spread).
    readonly property int currentPage: {
        const row = indexAt(contentX + width / 2, contentY + height / 2)
        const pages = row >= 0 ? pagesInRow(row) : []
        return pages.length > 0 ? pages[0].page : (count > 0 ? currentPageFallback : 0)
    }
    property int currentPageFallback: 0

    model: pageCount > 0 ? Math.ceil((pageCount + coverOffset) / columns) : 0
    spacing: Theme.pageSpacing
    topMargin: chromeInset + Theme.pageSpacing
    bottomMargin: Theme.pageSpacing * 2
    contentWidth: Math.max(width, leftInset + columns * document.maxPageWidth * zoom
                                  + (columns - 1) * gutter + 2 * Theme.islandMargin)
    flickableDirection: Flickable.AutoFlickIfNeeded
    boundsBehavior: Flickable.StopAtBounds
    cacheBuffer: Math.max(0, height)
    reuseItems: true
    clip: true
    focus: true

    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
    ScrollBar.horizontal: ScrollBar { policy: ScrollBar.AsNeeded }

    onCurrentPageChanged: if (currentPage >= 0) currentPageFallback = currentPage
    onZoomChanged: renderTimer.restart()

    Timer {
        id: renderTimer
        interval: 180
        onTriggered: view.renderZoom = view.zoom
    }

    delegate: Item {
        id: row
        required property int index
        readonly property var pages: view.pagesInRow(index)

        /// The page's item in this row, or null.
        function pageItem(page) {
            for (let i = 0; i < pageRepeater.count; ++i) {
                const item = pageRepeater.itemAt(i)
                if (item && item.page === page)
                    return item
            }
            return null
        }

        width: view.contentWidth
        height: {
            let tallest = 0
            for (const entry of pages)
                tallest = Math.max(tallest, view.document.pageSize(entry.page).height)
            return tallest * view.zoom
        }

        Repeater {
            id: pageRepeater
            model: row.pages
            PageView {
                required property var modelData
                page: modelData.page
                x: view.pageX(modelData.page, modelData.column)
            }
        }
    }

    // One page: a cached preview, the sharp render, search hits, the text selection and
    // the pointer handling.
    component PageView: Rectangle {
        id: pageView

        property int page: 0
        readonly property size points: view.document.pageSize(page)
        // The last part changes when the page is edited, so it is drawn again.
        readonly property string url: "image://pages/" + view.document.docId + "/" + page + "/" + AppSettings.pageAppearance
                                      + "/" + (view.document.revision, view.document.pageRevision(page))
        readonly property var links: view.document.status === PdfDocument.Ready ? view.document.links(page) : []

        /// The index of the link at (x, y) in page points, or -1.
        function linkAt(x, y) {
            for (let i = 0; i < links.length; ++i) {
                const l = links[i]
                if (x >= l.x && x <= l.x + l.width && y >= l.y && y <= l.y + l.height)
                    return i
            }
            return -1
        }

        width: points.width * view.zoom
        height: points.height * view.zoom
        color: Theme.paper

        Image {
            // Cheap and cached: shown at once, and under the sharp render while it loads.
            anchors.fill: parent
            asynchronous: true
            source: pageView.url + "?preview"
            sourceSize.width: 180
            smooth: true
            retainWhileLoading: true
        }

        Image {
            id: sharp
            anchors.fill: parent
            asynchronous: true
            cache: false
            source: pageView.url
            sourceSize.width: Math.round(pageView.points.width * view.renderZoom * Screen.devicePixelRatio)
            smooth: true
            // The last drawing stays up while the page is drawn again after a change.
            retainWhileLoading: true
            visible: status === Image.Ready || status === Image.Loading
        }

        Rectangle {
            anchors.fill: parent
            color: "transparent"
            border.color: Theme.paperEdge
            border.width: Theme.darkPages ? 0 : 1
        }

        Repeater {
            model: view.document.search.revision >= 0 ? view.document.search.rectsOnPage(pageView.page) : []
            delegate: Rectangle {
                required property var modelData
                x: modelData.x * view.zoom - 1
                y: modelData.y * view.zoom - 1
                width: modelData.width * view.zoom + 2
                height: modelData.height * view.zoom + 2
                radius: 2
                color: modelData.current ? Theme.searchCurrent : Theme.searchHit
            }
        }

        Repeater {
            model: view.selection.revision >= 0 ? view.selection.rectsOnPage(pageView.page) : []
            delegate: Rectangle {
                required property rect modelData
                x: modelData.x * view.zoom
                y: modelData.y * view.zoom
                width: modelData.width * view.zoom
                height: modelData.height * view.zoom
                color: Theme.textSelection
            }
        }

        MouseArea {
            id: pointer
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: overLink >= 0 && !selecting ? Qt.PointingHandCursor
                       : selecting || (overText && (!view.handTool || view.handSelectsText)) ? Qt.IBeamCursor
                       : view.handTool ? (view.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor)
                       : Qt.ArrowCursor

            property bool overText: false
            property bool selecting: false
            property int overLink: -1
            /// The link a press started on: released over it, it's followed.
            property int pressedLink: -1

            onExited: {
                view.loupeAt = null
                overText = false
                overLink = -1
                view.linkHovered(-1, -1)
            }

            onPositionChanged: mouse => {
                const x = mouse.x / view.zoom
                const y = mouse.y / view.zoom
                if (view.loupeEnabled)
                    view.loupeAt = { page: pageView.page, x: x, y: y }
                if (selecting) {
                    view.dragSelection(mapToItem(view, mouse.x, mouse.y))
                    return
                }
                overLink = pageView.linkAt(x, y)
                if (pressedLink >= 0 && overLink !== pressedLink)
                    pressedLink = -1
                view.linkHovered(pressed ? -1 : pageView.page, overLink)
                overText = overLink < 0 && view.selection.hasTextAt(pageView.page, x, y)
            }

            onPressed: mouse => {
                const x = mouse.x / view.zoom
                const y = mouse.y / view.zoom
                view.forceActiveFocus()

                if (mouse.button === Qt.RightButton) {
                    contextMenu.popup()
                    return
                }

                view.linkHovered(-1, -1)
                pressedLink = mouse.modifiers === Qt.NoModifier ? pageView.linkAt(x, y) : -1
                if (pressedLink >= 0)
                    return

                if ((mouse.modifiers & Qt.ShiftModifier) && view.selection.hasSelection) {
                    view.selection.extend(pageView.page, x, y)
                } else {
                    const clicks = view.countClick(mapToItem(view, mouse.x, mouse.y))
                    const onText = view.selection.hasTextAt(pageView.page, x, y)
                    if (!onText || (view.handTool && !view.handSelectsText)) {
                        view.selection.clear()
                        // The hand moves the pages: let the view take the drag.
                        if (view.handTool)
                            mouse.accepted = false
                        return
                    }
                    view.selection.start(pageView.page, x, y,
                                         clicks >= 3 ? TextSelection.Lines
                                         : clicks === 2 ? TextSelection.Words
                                         : TextSelection.Characters)
                }
                selecting = true
                view.dragPoint = mapToItem(view, mouse.x, mouse.y)
                view.focusPage = pageView.page
                autoScroll.start()
            }

            onReleased: {
                const link = pressedLink
                finish()
                if (link >= 0)
                    view.followLink(pageView.page, link)
            }
            onCanceled: finish()

            function finish() {
                selecting = false
                pressedLink = -1
                autoScroll.stop()
            }
        }
    }

    // ---- Links --------------------------------------------------------------------

    /// Follows link `index` of `page`: within the document it goes to the target, other
    /// links open in the browser or mail app.
    function followLink(page, index) {
        const link = document.links(page)[index]
        if (!link)
            return
        linkHovered(-1, -1)
        if (link.uri !== "")
            Qt.openUrlExternally(link.uri)
        else
            goTo(link.page, link.targetY)
    }

    /// The link being hovered ({ page, index }), shown in a preview after a short pause.
    property var hoveredLink: null

    function linkHovered(page, index) {
        if (page < 0 || index < 0) {
            hoveredLink = null
            linkPreviewTimer.stop()
            linkPreview.preview = ({})
            return
        }
        if (hoveredLink && hoveredLink.page === page && hoveredLink.index === index)
            return
        hoveredLink = { page: page, index: index }
        linkPreview.preview = ({})
        linkPreviewTimer.restart()
    }

    Timer {
        id: linkPreviewTimer
        interval: 350
        onTriggered: {
            const link = view.hoveredLink
            if (!link)
                return
            const preview = view.document.linkPreview(link.page, link.index)
            const rect = view.document.links(link.page)[link.index]
            const topLeft = view.viewPoint(link.page, rect.x, rect.y)
            if (!preview.caption || !topLeft)
                return
            view.linkAnchor = Qt.rect(topLeft.x, topLeft.y, rect.width * view.zoom, rect.height * view.zoom)
            linkPreview.preview = preview
        }
    }

    /// The hovered link's rectangle in view coordinates.
    property rect linkAnchor

    LinkPreview {
        id: linkPreview
        objectName: "linkPreview"
        parent: view
        z: 10
        document: view.document
        visible: preview.caption !== undefined
        // Below the link, or above it when there's no room; kept inside the view.
        x: Math.max(8, Math.min(view.linkAnchor.x, view.width - width - 8))
        y: view.linkAnchor.y + view.linkAnchor.height + 6 + height <= view.height - 8
            ? view.linkAnchor.y + view.linkAnchor.height + 6
            : Math.max(view.chromeInset, view.linkAnchor.y - height - 6)
    }
    onContentYChanged: if (hoveredLink) linkHovered(-1, -1)

    // ---- Loupe --------------------------------------------------------------------
    // A magnified view of the page centred on the pointer. The page is drawn once at the
    // loupe's zoom and moved under the lens, so following the pointer costs nothing.

    property bool loupeEnabled: false
    /// Where the pointer is: { page, x, y } in page points, or null off the pages.
    property var loupeAt: null
    onLoupeEnabledChanged: if (!loupeEnabled) loupeAt = null

    Item {
        id: loupe
        objectName: "loupe"
        parent: view
        z: 9
        readonly property var shape: AppSettings.currentLoupeShape
        readonly property real magnification: AppSettings.loupeMagnification
        readonly property var at: view.loupeAt
        readonly property point centre: at ? (view.viewPoint(at.page, at.x, at.y) || Qt.point(-1000, -1000))
                                           : Qt.point(-1000, -1000)
        readonly property size points: at ? view.document.pageSize(at.page) : Qt.size(1, 1)
        readonly property real scale: view.zoom * magnification

        visible: view.loupeEnabled && at !== null
        enabled: false
        width: shape.width
        height: shape.height
        x: centre.x - width / 2
        y: centre.y - height / 2

        Rectangle {
            anchors.fill: parent
            anchors.margins: -1
            radius: loupe.shape.radius + 1
            color: "transparent"
            border.color: Qt.rgba(0, 0, 0, 0.3)
            border.width: 10
            opacity: 0.25
        }

        Item {
            id: lensContent
            anchors.fill: parent
            // The software renderer has no shader effects: a plain rectangular clip there.
            clip: GraphicsInfo.api === GraphicsInfo.Software
            layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: lensMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1
            }

            Rectangle {
                anchors.fill: parent
                color: Theme.paper
            }
            Image {
                asynchronous: true
                smooth: true
                source: loupe.at ? "image://pages/" + view.document.docId + "/" + loupe.at.page + "/"
                                   + AppSettings.pageAppearance + "/"
                                   + (view.document.revision, view.document.pageRevision(loupe.at.page)) : ""
                sourceSize.width: Math.min(8192, Math.round(loupe.points.width * loupe.scale * Screen.devicePixelRatio))
                width: loupe.points.width * loupe.scale
                height: loupe.points.height * loupe.scale
                x: loupe.at ? loupe.width / 2 - loupe.at.x * loupe.scale : 0
                y: loupe.at ? loupe.height / 2 - loupe.at.y * loupe.scale : 0
            }
        }
        Item {
            id: lensMask
            anchors.fill: parent
            layer.enabled: true
            visible: false
            Rectangle {
                anchors.fill: parent
                radius: loupe.shape.radius
            }
        }

        // A dark hairline outside a light ring, readable on any page colour.
        Rectangle {
            anchors.fill: parent
            radius: loupe.shape.radius
            color: "transparent"
            border.color: Qt.rgba(1, 1, 1, 0.6)
            border.width: 3
        }
        Rectangle {
            anchors.fill: parent
            radius: loupe.shape.radius
            color: "transparent"
            border.color: Qt.rgba(0, 0, 0, 0.35)
            border.width: 1
        }
    }

    // ---- Selection helpers ---------------------------------------------------

    /// Last pointer position during a selection drag, in view coordinates.
    property point dragPoint
    /// The page the selection's moving end is on.
    property int focusPage: 0

    property real lastClickTime: 0
    property point lastClickPoint
    property int clickCount: 0

    /// 1 for a single click, 2 for a double click, 3 for a triple click.
    function countClick(point) {
        const now = Date.now()
        const near = Math.abs(point.x - lastClickPoint.x) < 5 && Math.abs(point.y - lastClickPoint.y) < 5
        clickCount = near && now - lastClickTime < Qt.styleHints.mouseDoubleClickInterval
                ? Math.min(clickCount + 1, 3) : 1
        lastClickTime = now
        lastClickPoint = point
        return clickCount
    }

    /// The page under a view point, and the point in that page's coordinates. Between
    /// pages, or past the first or last one, it uses the nearest page.
    function pagePoint(point) {
        const cx = contentX + point.x
        const cy = contentY + point.y
        let row = itemAt(cx, cy) || itemAt(cx, cy - spacing) || itemAt(cx, cy + spacing)
        if (!row)
            row = itemAtIndex(rowOf(focusPage))
        if (!row || row.pages.length === 0)
            return null
        // In a spread, the page on the pointer's side of the gutter.
        let entry = row.pages[0]
        if (row.pages.length > 1) {
            const right = row.pageItem(row.pages[1].page)
            if (right && cx - row.x >= right.x - gutter / 2)
                entry = row.pages[1]
        }
        const item = row.pageItem(entry.page)
        if (!item)
            return null
        return { page: entry.page, x: (cx - row.x - item.x) / zoom, y: (cy - row.y - item.y) / zoom }
    }

    /// The view coordinates of a point on a page, or null if the page isn't laid out.
    function viewPoint(page, x, y) {
        const row = itemAtIndex(rowOf(page))
        const item = row ? row.pageItem(page) : null
        if (!item)
            return null
        return Qt.point(row.x + item.x + x * zoom - contentX, row.y + item.y + y * zoom - contentY)
    }

    function dragSelection(point) {
        dragPoint = point
        const target = pagePoint(point)
        if (!target)
            return
        focusPage = target.page
        selection.extend(target.page, target.x, target.y)
    }

    // Scrolls while a selection drag is held near the top or bottom edge.
    Timer {
        id: autoScroll
        interval: 16
        repeat: true
        onTriggered: {
            const edge = 40
            const top = view.chromeInset
            let step = 0
            if (view.dragPoint.y < top + edge)
                step = -Math.min(30, (top + edge - view.dragPoint.y) / 2)
            else if (view.dragPoint.y > view.height - edge)
                step = Math.min(30, (view.dragPoint.y - view.height + edge) / 2)
            if (step === 0)
                return
            const minY = view.originY - view.topMargin
            const maxY = Math.max(minY, view.originY + view.contentHeight + view.bottomMargin - view.height)
            view.contentY = Math.max(minY, Math.min(maxY, view.contentY + step))
            view.dragSelection(view.dragPoint)
        }
    }

    Menu {
        id: contextMenu
        MenuItem {
            text: qsTr("Copy")
            enabled: view.selection.hasSelection
            onTriggered: view.selection.copy()
        }
        MenuItem {
            text: qsTr("Select All")
            onTriggered: view.selection.selectAll()
        }
    }

    /// Zooms to `newZoom`, keeping the page point under (x, y) in view coordinates
    /// where it is.
    function zoomAt(newZoom, x, y) {
        newZoom = Math.max(minZoom, Math.min(maxZoom, newZoom))
        if (Math.abs(newZoom - zoom) < 0.0001 || count === 0)
            return

        // The page point under (x, y); off the pages, the nearest page's.
        const anchor = pagePoint(Qt.point(x, y)) || { page: currentPage, x: 0, y: 0 }

        zoom = newZoom
        forceLayout()
        positionViewAtIndex(rowOf(anchor.page), ListView.Contain)
        // Now move the view so that the point is under (x, y) again.
        const moved = viewPoint(anchor.page, anchor.x, anchor.y)
        if (moved) {
            contentX += moved.x - x
            contentY += moved.y - y
        }
        const maxX = Math.max(0, contentWidth - width)
        contentX = Math.max(0, Math.min(maxX, contentX))
        const minY = originY - topMargin
        const maxY = Math.max(minY, originY + contentHeight + bottomMargin - height)
        contentY = Math.max(minY, Math.min(maxY, contentY))
    }

    function zoomBy(factor) { zoomAt(zoom * factor, width / 2, height / 2) }

    /// Shows `page`, with the point `y` points from its top (or the top of the page)
    /// just below the toolbar.
    function goTo(page, y) {
        if (page < 0 || page >= pageCount)
            return
        positionViewAtIndex(rowOf(page), ListView.Beginning)
        const item = itemAtIndex(rowOf(page))
        if (!item)
            return
        const pageItem = item.pageItem(page)
        const offset = (pageItem ? pageItem.y : 0) + (y !== undefined && y > 0 ? y * zoom : 0)
        const minY = originY - topMargin
        const maxY = Math.max(minY, originY + contentHeight + bottomMargin - height)
        contentY = Math.max(minY, Math.min(maxY, item.y + offset - chromeInset - 8))
        currentPageFallback = page
    }

    function fitWidthZoom() {
        const room = width - leftInset - 2 * Theme.islandMargin - (columns - 1) * gutter
        return Math.max(minZoom, Math.min(maxZoom, room / (columns * document.maxPageWidth)))
    }

    function fitWidth() {
        if (document.maxPageWidth > 0)
            zoomAt(fitWidthZoom(), width / 2, height / 2)
    }

    /// For a newly opened document: fit the width and start at the top of the first page.
    function showFromStart() {
        if (document.maxPageWidth > 0)
            zoom = renderZoom = fitWidthZoom()
        forceLayout()
        // positionViewAtBeginning() ignores topMargin here; set it directly.
        contentY = originY - topMargin
        contentX = 0
    }

    /// Ctrl + wheel (⌘ + wheel on macOS) zooms around the pointer. Called by the pane's
    /// wheel layer above the list: handled here the list would scroll as well.
    function wheelZoom(event, position) {
        // Taken: the list mustn't scroll as well.
        event.accepted = true
        const steps = event.angleDelta.y / 120
        zoomAt(zoom * Math.pow(1.1, steps), position.x, position.y)
    }

    // Trackpad and touchscreen pinch.
    PinchHandler {
        id: pinch
        target: null
        property real startZoom: 1
        onActiveChanged: if (active) startZoom = view.zoom
        onActiveScaleChanged: view.zoomAt(startZoom * activeScale, centroid.position.x, centroid.position.y)
    }
}
