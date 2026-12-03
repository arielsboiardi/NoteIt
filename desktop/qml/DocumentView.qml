// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects
import QtQuick.Shapes
import NoteIt

// Continuous vertical scrolling through the pages, with zoom.
//
// Each page shows a small, cached preview at once and a sharp render on top when it's
// ready. The sharp render follows the zoom after a short pause, so a pinch doesn't start
// a new render on every step.
//
// Pointer, with the hand tool: over text, dragging selects (double-click a word,
// triple-click a line, Shift-click extends) when `handSelectsText` is on; anywhere else
// dragging moves the pages. With the select tool, dragging over text selects it and
// elsewhere does nothing; finished, a selection shows the markup bar above it.
//
// Annotation tools: highlight, underline and strikethrough mark the text selected by a
// drag when it ends; the pen draws, the area tool drags out a box, and the note tool
// places a note and opens it for typing.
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
    readonly property bool markupTool: tool === "highlight" || tool === "underline" || tool === "strikeOut"
    /// Tools that draw on the page rather than select text.
    readonly property bool drawTool: tool === "ink" || tool === "area" || tool === "note"
    readonly property bool annotating: markupTool || drawTool
    /// True while a drag is selecting text.
    property bool selectingText: false

    /// The PDF kind of a text-markup tool.
    function markupKind(tool) {
        return tool === "strikeOut" ? "strikeout" : tool
    }

    onToolChanged: closeNote()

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

        // What the pen or the area tool is drawing, until it's added to the page.
        Shape {
            anchors.fill: parent
            visible: pointer.inkPoints.length > 1
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: pointer.drawStyle.color
                strokeWidth: pointer.drawStyle.width * view.zoom
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathPolyline { path: pointer.inkPoints.map(p => Qt.point(p.x * view.zoom, p.y * view.zoom)) }
            }
        }
        Rectangle {
            visible: pointer.areaRect.width > 0
            x: pointer.areaRect.x * view.zoom - border.width / 2
            y: pointer.areaRect.y * view.zoom - border.width / 2
            width: pointer.areaRect.width * view.zoom + border.width
            height: pointer.areaRect.height * view.zoom + border.width
            color: "transparent"
            border.color: pointer.drawStyle.color
            border.width: Math.max(1, pointer.drawStyle.width * view.zoom)
        }

        MouseArea {
            id: pointer
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: view.drawTool ? Qt.CrossCursor
                       : overLink >= 0 && !selecting ? Qt.PointingHandCursor
                       : selecting || (overText && (!view.handTool || view.handSelectsText)) ? Qt.IBeamCursor
                       : view.handTool ? (view.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor)
                       : Qt.ArrowCursor

            property bool overText: false
            property bool selecting: false
            property int overLink: -1
            /// The link a press started on: released over it, it's followed.
            property int pressedLink: -1
            /// The stroke being drawn with the pen, in page points.
            property var inkPoints: []
            property bool drawingArea: false
            property point areaStart
            /// The box being dragged out with the area tool, in page points.
            property rect areaRect
            readonly property var drawStyle: AppSettings.toolStylesJson, AppSettings.toolStyle(view.tool)

            /// A page point kept on the page.
            function clamped(x, y) {
                return Qt.point(Math.max(0, Math.min(pageView.points.width, x)),
                                Math.max(0, Math.min(pageView.points.height, y)))
            }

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
                if (inkPoints.length > 0) {
                    const p = clamped(x, y)
                    const last = inkPoints[inkPoints.length - 1]
                    // Skip points closer than half a screen pixel.
                    if (Math.hypot(p.x - last.x, p.y - last.y) * view.zoom >= 0.5)
                        inkPoints = inkPoints.concat([p])
                    return
                }
                if (drawingArea) {
                    const p = clamped(x, y)
                    areaRect = Qt.rect(Math.min(p.x, areaStart.x), Math.min(p.y, areaStart.y),
                                       Math.abs(p.x - areaStart.x), Math.abs(p.y - areaStart.y))
                    return
                }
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
                // A click on the page closes an open note (it saves itself).
                view.closeNote()

                if (view.tool === "ink") {
                    view.selection.clear()
                    inkPoints = [clamped(x, y)]
                    return
                }
                if (view.tool === "area") {
                    view.selection.clear()
                    areaStart = clamped(x, y)
                    areaRect = Qt.rect(areaStart.x, areaStart.y, 0, 0)
                    drawingArea = true
                    return
                }
                if (view.tool === "note") {
                    view.selection.clear()
                    const id = view.document.addNote(pageView.page, Qt.point(x, y), drawStyle.color)
                    if (id > 0)
                        view.editNote(pageView.page, id, true)
                    return
                }

                // Links are followed with the reading tools only.
                pressedLink = mouse.modifiers === Qt.NoModifier && !view.annotating ? pageView.linkAt(x, y) : -1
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
                view.selectingText = true
                view.dragPoint = mapToItem(view, mouse.x, mouse.y)
                view.focusPage = pageView.page
                autoScroll.start()
            }

            onReleased: {
                const link = pressedLink
                const markup = selecting && view.markupTool
                finishDrawing(true)
                finish()
                if (link >= 0)
                    view.followLink(pageView.page, link)
                else if (markup && view.selection.hasSelection)
                    view.selection.markup(view.markupKind(view.tool), drawStyle.color)
            }
            onCanceled: {
                finishDrawing(false)
                finish()
            }

            function finish() {
                selecting = false
                view.selectingText = false
                pressedLink = -1
                autoScroll.stop()
            }

            /// Adds what the pen or the area tool drew to the page (or drops it).
            function finishDrawing(keep) {
                if (keep && inkPoints.length > 1)
                    view.document.addInk(pageView.page, [inkPoints], drawStyle.color, drawStyle.width)
                // Too small to be meant: a click, not a box.
                if (keep && drawingArea && areaRect.width * view.zoom > 4 && areaRect.height * view.zoom > 4)
                    view.document.addArea(pageView.page, areaRect, drawStyle.color, drawStyle.width)
                inkPoints = []
                drawingArea = false
                areaRect = Qt.rect(0, 0, 0, 0)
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

    // ---- Notes ----------------------------------------------------------------------
    // A note opens as a card beside its marker: type into it, change its colour or
    // delete it. It saves when it closes (a click on the page, Esc, another tool).

    /// The open note: { page, id, fresh (just placed) }, or null.
    property var openNote: null

    function editNote(page, id, fresh) {
        closeNote()
        const note = document.annotations(page).find(a => a.id === id)
        if (!note)
            return
        openNote = { page: page, id: id, fresh: fresh === true, rect: Qt.rect(note.x, note.y, note.width, note.height),
                     text: note.contents, color: note.color }
        noteCard.text = note.contents
        Qt.callLater(noteCard.focusText)
    }

    function closeNote() {
        const note = openNote
        if (!note)
            return
        openNote = null
        const text = noteCard.text.trim() === "" ? "" : noteCard.text
        if (text === "") {
            // An empty note goes. Just placed and untouched: take back placing it.
            if (note.fresh && document.undoName === "Add Note" && document.canUndo)
                document.undo()
            else
                document.removeAnnotation(note.page, note.id)
        } else if (text !== note.text) {
            document.setAnnotationContents(note.page, note.id, text)
        }
        forceActiveFocus()
    }

    NoteCard {
        id: noteCard
        objectName: "noteCard"
        parent: view
        z: 11
        visible: view.openNote !== null
        // Right of the note, or left of it when there's no room; kept inside the view.
        readonly property point marker: view.openNote
            ? (view.viewPoint(view.openNote.page, view.openNote.rect.x, view.openNote.rect.y) || Qt.point(-1000, -1000))
            : Qt.point(-1000, -1000)
        readonly property real markerWidth: view.openNote ? view.openNote.rect.width * view.zoom : 0
        x: marker.x + markerWidth + 8 + width <= view.width - 8
           ? marker.x + markerWidth + 8 : Math.max(8, marker.x - width - 8)
        y: Math.max(view.chromeInset + 8, Math.min(marker.y, view.height - height - 8))
        tint: view.openNote ? view.openNote.color : "yellow"
        onColorPicked: color => {
            const note = view.openNote
            if (note && view.document.setAnnotationColor(note.page, note.id, color))
                view.openNote = Object.assign({}, note, { color: color, fresh: false })
        }
        onDeleteRequested: {
            noteCard.text = ""
            view.closeNote()
        }
        onCloseRequested: view.closeNote()
    }

    // ---- Markup bar ---------------------------------------------------------------
    // Above finished text selected with the reading tools: highlight in a colour,
    // underline, strike through, copy.

    readonly property var selectionAnchor: {
        if (selectingText || annotating || !selection.hasSelection || selection.revision < 0)
            return null
        const rects = selection.rectsOnPage(focusPage)
        if (rects.length === 0)
            return null
        let top = rects[0]
        for (const r of rects)
            if (r.y < top.y)
                top = r
        return { page: focusPage, x: top.x, y: top.y, height: top.height }
    }

    Island {
        id: markupBar
        objectName: "markupBar"
        parent: view
        z: 10
        readonly property point at: view.selectionAnchor
            ? (view.viewPoint(view.selectionAnchor.page, view.selectionAnchor.x, view.selectionAnchor.y) || Qt.point(-1000, -1000))
            : Qt.point(-1000, -1000)
        visible: view.selectionAnchor !== null && at.x > -1000
        x: Math.max(8, Math.min(at.x, view.width - width - 8))
        // Above the selection, or below its first line when that's under the toolbar.
        y: at.y - height - 8 >= view.chromeInset
           ? at.y - height - 8
           : at.y + (view.selectionAnchor ? view.selectionAnchor.height * view.zoom : 0) + 8

        Repeater {
            model: Theme.markupColors
            AbstractButton {
                required property var modelData
                objectName: "markup-" + modelData.name
                width: 26
                height: 28
                hoverEnabled: true
                focusPolicy: Qt.NoFocus
                ToolTip.visible: hovered
                ToolTip.delay: 600
                ToolTip.text: qsTr("Highlight %1").arg(modelData.title)
                contentItem: Item {
                    Rectangle {
                        anchors.centerIn: parent
                        width: parent.parent.hovered ? 18 : 16
                        height: width
                        radius: width / 2
                        color: modelData.color
                        border.color: Qt.rgba(0, 0, 0, 0.15)
                        border.width: 0.5
                    }
                }
                background: null
                onClicked: view.selection.markup("highlight", modelData.color)
            }
        }
        Rectangle { width: 1; height: 18; anchors.verticalCenter: parent.verticalCenter; color: Theme.separator }
        ChromeButton {
            objectName: "markup-underline"
            iconName: "underline"
            tip: qsTr("Underline")
            onClicked: view.selection.markup("underline", AppSettings.toolStyle("underline").color)
        }
        ChromeButton {
            objectName: "markup-strikeout"
            iconName: "strikethrough"
            tip: qsTr("Strikethrough")
            onClicked: view.selection.markup("strikeout", AppSettings.toolStyle("strikeOut").color)
        }
        Rectangle { width: 1; height: 18; anchors.verticalCenter: parent.verticalCenter; color: Theme.separator }
        ChromeButton {
            iconName: "copy"
            tip: qsTr("Copy")
            onClicked: view.selection.copy()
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

    Keys.onEscapePressed: event => {
        if (openNote)
            closeNote()
        else if (selection.hasSelection)
            selection.clear()
        else
            event.accepted = false
    }

    Menu {
        id: contextMenu
        MenuItem {
            text: qsTr("Copy")
            enabled: view.selection.hasSelection
            onTriggered: view.selection.copy()
        }
        MenuItem {
            text: qsTr("Highlight")
            visible: view.selection.hasSelection
            height: visible ? implicitHeight : 0
            onTriggered: view.selection.markup("highlight", AppSettings.toolStyle("highlight").color)
        }
        MenuItem {
            text: qsTr("Underline")
            visible: view.selection.hasSelection
            height: visible ? implicitHeight : 0
            onTriggered: view.selection.markup("underline", AppSettings.toolStyle("underline").color)
        }
        MenuItem {
            text: qsTr("Strikethrough")
            visible: view.selection.hasSelection
            height: visible ? implicitHeight : 0
            onTriggered: view.selection.markup("strikeout", AppSettings.toolStyle("strikeOut").color)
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
