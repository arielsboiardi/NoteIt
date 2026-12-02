// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects
import QtQuick.Layouts
import NoteIt

// The floating sidebar: page thumbnails, the outline, annotations and search.
Item {
    id: sidebar

    required property DocumentPane pane
    readonly property PdfDocument document: pane.document
    readonly property DocumentView view: pane.view

    readonly property var tabs: [
        { id: "pages", icon: "rows-2", title: qsTr("Pages") },
        { id: "outline", icon: "list-tree", title: qsTr("Outline") },
        { id: "annotations", icon: "highlighter", title: qsTr("Annotations") },
        { id: "search", icon: "search", title: qsTr("Search") }
    ]

    function focusSearch() { searchPanel.focusField() }

    RectangularShadow {
        anchors.fill: card
        radius: card.radius
        offset.y: 5
        blur: 24
        color: Theme.islandShadow
    }

    Rectangle {
        id: card
        anchors.fill: parent
        radius: 14
        color: Qt.alpha(Theme.island, Theme.islandOpacity)
        border.color: Theme.islandEdge
        border.width: 0.5
        clip: true

        RowLayout {
            id: tabStrip
            x: 7
            y: 7
            width: parent.width - 14
            spacing: 2

            Repeater {
                model: sidebar.tabs
                ChromeButton {
                    required property var modelData
                    Layout.fillWidth: true
                    iconName: modelData.icon
                    active: sidebar.pane.sidebarTab === modelData.id
                    tip: modelData.title
                    contentItem: Item {
                        implicitHeight: 18
                        Icon {
                            anchors.centerIn: parent
                            name: parent.parent.iconName
                            color: parent.parent.foreground
                        }
                    }
                    onClicked: sidebar.pane.sidebarTab = modelData.id
                }
            }
        }

        Rectangle {
            id: divider
            y: tabStrip.y + tabStrip.height + 7
            width: parent.width
            height: 1
            color: Theme.separator
        }

        StackLayout {
            anchors.top: divider.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            currentIndex: ["pages", "outline", "annotations", "search"].indexOf(sidebar.pane.sidebarTab)

            ThumbnailsPanel { document: sidebar.document; view: sidebar.view }
            OutlinePanel { document: sidebar.document; view: sidebar.view }
            Item {
                EmptyPanel {
                    anchors.centerIn: parent
                    width: parent.width
                    iconName: "highlighter"
                    title: qsTr("No Annotations")
                    message: qsTr("Highlights, notes and drawings will appear here.")
                }
            }
            SearchPanel { id: searchPanel; document: sidebar.document; view: sidebar.view }
        }
    }

    // ---- Panels ---------------------------------------------------------------

    component ThumbnailsPanel: GridView {
        id: thumbnails

        required property PdfDocument document
        required property DocumentView view
        readonly property int columns: width >= 300 ? 2 : 1
        readonly property real thumbWidth: Math.min(120, (width - 24 - (columns - 1) * 12) / columns)

        clip: true
        leftMargin: 12
        rightMargin: 12
        topMargin: 12
        bottomMargin: 12
        model: document.pageCount
        cellWidth: (width - 24) / columns
        cellHeight: thumbWidth * 1.4 + 8 + 6 + 16 + 12
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}

        readonly property int current: view.currentPage
        onCurrentChanged: if (!moving) positionViewAtIndex(current, GridView.Contain)

        delegate: Item {
            id: cell
            required property int index
            width: thumbnails.cellWidth
            height: thumbnails.cellHeight

            PageThumbnail {
                anchors.horizontalCenter: parent.horizontalCenter
                document: thumbnails.document
                page: cell.index
                thumbWidth: thumbnails.thumbWidth
                selected: thumbnails.current === cell.index
            }
            TapHandler { onTapped: thumbnails.view.goTo(cell.index) }
        }
    }

    component OutlinePanel: Item {
        id: outlinePanel

        required property PdfDocument document
        required property DocumentView view

        EmptyPanel {
            anchors.centerIn: parent
            width: parent.width
            visible: outlinePanel.document.outline.isEmpty
            iconName: "list-tree"
            title: qsTr("No Outline")
            message: qsTr("This document has no table of contents.")
        }

        ListView {
            anchors.fill: parent
            topMargin: 6
            bottomMargin: 6
            clip: true
            model: outlinePanel.document.outline
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}

            delegate: Rectangle {
                id: row
                required property int index
                required property string title
                required property int page
                required property real targetY
                required property int depth
                required property bool hasChildren
                required property bool expanded

                width: ListView.view.width
                height: Math.max(26, label.implicitHeight + 10)
                color: rowHover.hovered ? Theme.hover : "transparent"

                Icon {
                    id: chevron
                    x: row.depth * 14 + 8
                    anchors.verticalCenter: parent.verticalCenter
                    visible: row.hasChildren
                    name: "chevron-right"
                    size: 12
                    color: Theme.secondaryText
                    rotation: row.expanded ? 90 : 0
                    Behavior on rotation { NumberAnimation { duration: 120 } }
                    TapHandler { onTapped: outlinePanel.document.outline.toggle(row.index) }
                }
                Text {
                    id: label
                    anchors.left: chevron.right
                    anchors.leftMargin: 4
                    anchors.right: pageLabel.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.title
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    font.pixelSize: Theme.smallFontSize
                    color: Theme.text
                }
                Text {
                    id: pageLabel
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.page >= 0 ? row.page + 1 : ""
                    font.pixelSize: 12
                    font.features: { "tnum": 1 }
                    color: Theme.secondaryText
                }
                HoverHandler { id: rowHover }
                TapHandler {
                    onTapped: {
                        if (row.page >= 0)
                            outlinePanel.view.goTo(row.page, row.targetY)
                        else if (row.hasChildren)
                            outlinePanel.document.outline.toggle(row.index)
                    }
                    onDoubleTapped: if (row.hasChildren) outlinePanel.document.outline.toggle(row.index)
                }
            }
        }
    }

    component SearchPanel: Item {
        id: searchPanel

        required property PdfDocument document
        required property DocumentView view
        readonly property SearchModel search: document.search

        function focusField() {
            field.forceActiveFocus()
            field.selectAll()
        }

        Rectangle {
            id: fieldBox
            x: 10
            y: 10
            width: parent.width - 20
            height: 30
            radius: 7
            color: Theme.field
            border.color: field.activeFocus ? Theme.accent : Theme.separator
            border.width: field.activeFocus ? 1.5 : 1

            Icon {
                id: fieldIcon
                x: 8
                anchors.verticalCenter: parent.verticalCenter
                name: "search"
                size: 14
                color: Theme.secondaryText
            }
            TextField {
                id: field
                anchors.left: fieldIcon.right
                anchors.right: clear.left
                anchors.verticalCenter: parent.verticalCenter
                leftPadding: 6
                placeholderText: qsTr("Search document")
                placeholderTextColor: Theme.secondaryText
                color: Theme.text
                font.pixelSize: Theme.smallFontSize
                background: null
                text: searchPanel.search.query
                onTextEdited: searchPanel.search.query = text
                onAccepted: searchPanel.step(1)
                Keys.onEscapePressed: {
                    searchPanel.search.query = ""
                    searchPanel.view.forceActiveFocus()
                }
            }
            ChromeButton {
                id: clear
                anchors.right: parent.right
                anchors.rightMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                visible: field.text !== ""
                padding: 2
                iconName: "circle-x"
                iconSize: 14
                foreground: Theme.secondaryText
                onClicked: searchPanel.search.query = ""
            }
        }

        function show(index) {
            search.currentIndex = index
            if (index < 0)
                return
            const where = search.location(index)
            view.goTo(where.page, Math.max(0, where.top - 60))
            results.positionViewAtIndex(index, ListView.Contain)
        }

        function step(delta) {
            if (search.count === 0)
                return
            show((search.currentIndex + delta + search.count) % search.count)
        }

        EmptyPanel {
            anchors.centerIn: results
            width: parent.width
            visible: searchPanel.search.query.trim().length < 2
            iconName: "search"
            title: qsTr("Search")
            message: qsTr("Find words and phrases in this document.")
        }
        EmptyPanel {
            anchors.centerIn: results
            width: parent.width
            visible: searchPanel.search.query.trim().length >= 2 && !searchPanel.search.searching
                     && searchPanel.search.count === 0
            iconName: "search"
            title: qsTr("No Results")
            message: qsTr("Nothing matches “%1”.").arg(searchPanel.search.query.trim())
        }

        ListView {
            id: results
            anchors.top: fieldBox.bottom
            anchors.topMargin: 6
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            clip: true
            model: searchPanel.search
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}

            header: Item {
                width: ListView.view ? ListView.view.width : 0
                height: searchPanel.search.count > 0 ? 30 : 0
                Text {
                    visible: searchPanel.search.count > 0
                    x: 12
                    y: 6
                    text: qsTr("%n RESULT(S)", "", searchPanel.search.count) + (searchPanel.search.searching ? "…" : "")
                    font.pixelSize: Theme.captionFontSize
                    font.weight: Font.DemiBold
                    color: Theme.secondaryText
                }
            }

            delegate: Rectangle {
                id: hit
                required property int index
                required property int page
                required property string context

                width: ListView.view.width
                height: hitColumn.implicitHeight + 12
                color: searchPanel.search.currentIndex === index ? Theme.selection
                     : hitHover.hovered ? Theme.hover : "transparent"

                Column {
                    id: hitColumn
                    x: 12
                    y: 6
                    width: parent.width - 24
                    spacing: 2
                    Text {
                        text: qsTr("Page %1").arg(hit.page + 1)
                        font.pixelSize: Theme.captionFontSize
                        color: Theme.secondaryText
                    }
                    Text {
                        width: parent.width
                        text: hit.context
                        textFormat: Text.StyledText
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        font.pixelSize: Theme.smallFontSize
                        color: Theme.text
                    }
                }
                HoverHandler { id: hitHover }
                TapHandler { onTapped: searchPanel.show(hit.index) }
            }
        }
    }
}
