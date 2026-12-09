// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls.Basic
import NoteIt

// Three floating islands: sidebar, overview and page number on the left; the View /
// Annotate switch with its tools in the middle; zoom on the right. The middle island
// is centred but never closer than 14 to its neighbours. As the window narrows, the
// islands drop details (regular → compact → tight).
Item {
    id: topBar

    required property Item pane // a DocumentPane, which contains this: Qt 6.10 refuses the cycle
    readonly property DocumentView view: pane.view
    readonly property PdfDocument document: pane.document

    readonly property real islandHeight: 46
    /// "regular", "compact" or "tight".
    readonly property string density: width >= 940 ? "regular" : width >= 760 ? "compact" : "tight"

    implicitHeight: 70

    // ---- Left -------------------------------------------------------------------
    Island {
        id: left
        y: 12
        height: topBar.islandHeight
        padding: 10

        ChromeButton {
            iconName: "panel-left"
            active: topBar.pane.sidebarVisible && !topBar.pane.overviewVisible
            enabled: !topBar.pane.overviewVisible
            tip: Shortcuts.tip(qsTr("Sidebar"), Shortcuts.sidebar)
            onClicked: topBar.pane.sidebarVisible = !topBar.pane.sidebarVisible
        }
        ChromeButton {
            iconName: "layout-grid"
            active: topBar.pane.overviewVisible
            tip: Shortcuts.tip(qsTr("Page Overview"), Shortcuts.pageOverview)
            onClicked: topBar.pane.overviewVisible = !topBar.pane.overviewVisible
        }
        PageField {
            visible: topBar.density !== "tight"
            anchors.verticalCenter: parent.verticalCenter
            view: topBar.view
            document: topBar.document
            showCount: topBar.density === "regular"
        }
        // After a jump, until reading goes on (the shortcuts work all the time).
        // They fade in and out rather than pop.
        ChromeButton {
            objectName: "backButton"
            opacity: topBar.view.showsHistoryButtons ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: topBar.view.showsHistoryButtons ? 250 : 800; easing.type: Easing.InOutQuad } }
            iconName: "chevron-left"
            enabled: topBar.view.canGoBack
            tip: Shortcuts.tip(qsTr("Back"), Shortcuts.back)
            onClicked: topBar.view.goBack()
        }
        ChromeButton {
            opacity: topBar.view.showsHistoryButtons ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: topBar.view.showsHistoryButtons ? 250 : 800; easing.type: Easing.InOutQuad } }
            iconName: "chevron-right"
            enabled: topBar.view.canGoForward
            tip: Shortcuts.tip(qsTr("Forward"), Shortcuts.forward)
            onClicked: topBar.view.goForward()
        }
    }

    // ---- Middle -----------------------------------------------------------------
    Island {
        id: middle
        y: 12
        height: topBar.islandHeight
        padding: 6
        x: {
            const centred = (topBar.width - width) / 2
            const minX = left.x + left.width + Theme.islandMargin
            const maxX = right.x - Theme.islandMargin - width
            return Math.max(minX, Math.min(centred, maxX))
        }

        ModeSwitch {
            objectName: "modeSwitch"
            anchors.verticalCenter: parent.verticalCenter
            pane: topBar.pane
            tight: topBar.density === "tight"
        }
    }

    // ---- Right ------------------------------------------------------------------
    Island {
        id: right
        y: 12
        x: topBar.width - width
        height: topBar.islandHeight
        padding: 10

        ChromeButton {
            id: layoutButton
            objectName: "layoutButton"
            visible: topBar.density === "regular"
            iconName: AppSettings.currentPageLayout.icon
            tip: qsTr("Page Layout: %1").arg(AppSettings.currentPageLayout.title)
            onClicked: layoutMenu.popup(layoutButton, 0, layoutButton.height + 6)

            Menu {
                id: layoutMenu
                Repeater {
                    model: AppSettings.pageLayouts
                    MenuItem {
                        required property var modelData
                        required property int index
                        text: modelData.title
                        checkable: true
                        checked: AppSettings.pageLayout === modelData.id
                        onTriggered: AppSettings.pageLayout = modelData.id
                    }
                }
            }
        }
        Rectangle {
            visible: topBar.density === "regular"
            anchors.verticalCenter: parent.verticalCenter
            width: 7
            height: 18
            color: "transparent"
            Rectangle { anchors.centerIn: parent; width: 1; height: 18; color: Theme.separator }
        }
        ChromeButton {
            visible: topBar.density === "regular"
            iconName: "minus"
            tip: qsTr("Zoom Out")
            enabled: topBar.view.zoom > topBar.view.minZoom
            onClicked: topBar.view.zoomBy(0.8)
        }
        ChromeButton {
            id: zoomButton
            text: Math.round(topBar.view.zoom * 100) + "%"
            fontSize: Theme.smallFontSize
            tip: qsTr("Zoom")
            contentItem: Text {
                text: zoomButton.text
                font.pixelSize: Theme.smallFontSize
                font.features: { "tnum": 1 }
                color: Theme.text
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                width: Math.max(44, implicitWidth)
            }
            onClicked: zoomMenu.popup(zoomButton, 0, zoomButton.height + 6)

            Menu {
                id: zoomMenu
                MenuItem {
                    visible: topBar.density !== "regular"
                    height: visible ? implicitHeight : 0
                    text: qsTr("Zoom In")
                    onTriggered: topBar.view.zoomBy(1.25)
                }
                MenuItem {
                    visible: topBar.density !== "regular"
                    height: visible ? implicitHeight : 0
                    text: qsTr("Zoom Out")
                    onTriggered: topBar.view.zoomBy(0.8)
                }
                MenuItem { text: qsTr("Fit Width"); onTriggered: topBar.view.fitWidth() }
                MenuItem {
                    text: qsTr("Actual Size")
                    onTriggered: topBar.view.zoomAt(1, topBar.view.width / 2, topBar.view.height / 2)
                }
                MenuSeparator {}
                Repeater {
                    model: [50, 75, 100, 125, 150, 200, 300]
                    MenuItem {
                        required property int modelData
                        text: modelData + "%"
                        onTriggered: topBar.view.zoomAt(modelData / 100, topBar.view.width / 2, topBar.view.height / 2)
                    }
                }
                // The layout button is hidden in narrower windows; the choice lives here then.
                MenuSeparator {
                    visible: topBar.density !== "regular"
                    height: visible ? implicitHeight : 0
                }
                Repeater {
                    model: AppSettings.pageLayouts
                    MenuItem {
                        required property var modelData
                        visible: topBar.density !== "regular"
                        height: visible ? implicitHeight : 0
                        text: modelData.title
                        checkable: true
                        checked: AppSettings.pageLayout === modelData.id
                        onTriggered: AppSettings.pageLayout = modelData.id
                    }
                }
            }
        }
        ChromeButton {
            visible: topBar.density === "regular"
            iconName: "plus"
            tip: qsTr("Zoom In")
            enabled: topBar.view.zoom < topBar.view.maxZoom
            onClicked: topBar.view.zoomBy(1.25)
        }
    }

    // The page number: type a number and press Enter to go there.
    component PageField: Row {
        id: field

        required property DocumentView view
        required property PdfDocument document
        property bool showCount: true

        leftPadding: 8
        rightPadding: 4
        spacing: 6

        TextField {
            id: input
            width: 38
            height: 24
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignHCenter
            font.pixelSize: Theme.smallFontSize
            font.features: { "tnum": 1 }
            color: Theme.text
            padding: 0
            validator: IntValidator { bottom: 1; top: Math.max(1, field.document.pageCount) }
            text: String(field.view.currentPage + 1)
            background: Rectangle {
                radius: 4
                color: Theme.field
                border.color: input.activeFocus ? Theme.accent : Theme.separator
            }
            onAccepted: {
                const page = parseInt(text) - 1
                if (page >= 0 && page < field.document.pageCount)
                    field.view.jumpTo(page)
                text = Qt.binding(() => String(field.view.currentPage + 1))
                field.view.forceActiveFocus()
            }
            onActiveFocusChanged: if (!activeFocus) text = Qt.binding(() => String(field.view.currentPage + 1))
            ToolTip.visible: hovered && !activeFocus
            ToolTip.delay: 600
            ToolTip.text: qsTr("Page %1 of %2").arg(field.view.currentPage + 1).arg(field.document.pageCount)
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: field.showCount
            text: "/ " + field.document.pageCount
            font.pixelSize: Theme.smallFontSize
            font.features: { "tnum": 1 }
            color: Theme.secondaryText
        }
    }
}
