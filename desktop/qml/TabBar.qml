// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Shapes
import NoteIt

// Browser-style tabs: Home, one tab per document, then "+". Dragging an empty part of
// the bar moves the window; double-clicking it maximises.
Rectangle {
    id: bar

    required property Workspace workspace
    /// Room on the left for the window buttons when the tabs share the title bar.
    property real leadingInset: 8

    readonly property real tabHeight: 44
    /// Tab contents sit this far above the bottom, centred in the rest.
    readonly property real contentLift: 8
    readonly property real contentHeight: tabHeight - contentLift

    /// A ≡ button at the end that opens the app's menus (Windows and Linux).
    property bool showsMenuButton: false

    signal openRequested()
    signal menuRequested(Item button)

    implicitHeight: 52
    color: Qt.rgba(Theme.tabStrip.r, Theme.tabStrip.g, Theme.tabStrip.b, 0.85)

    DragHandler {
        target: null
        onActiveChanged: if (active) bar.Window.window.startSystemMove()
    }
    TapHandler {
        onDoubleTapped: {
            const window = bar.Window.window
            window.visibility = window.visibility === Window.Maximized ? Window.Windowed : Window.Maximized
        }
    }

    readonly property real availableForTabs: width - leadingInset - 44 - 40 - 40 - (showsMenuButton ? 40 : 0)
    readonly property real tabWidth: workspace.count > 0
        ? Math.max(72, Math.min(220, availableForTabs / workspace.count - 1)) : 220

    Row {
        id: tabs
        x: bar.leadingInset
        anchors.bottom: parent.bottom
        height: bar.tabHeight

        Tab {
            id: homeTab
            width: 44
            selected: bar.workspace.currentIndex === -1
            tip: Shortcuts.tip(qsTr("Home"), Shortcuts.home)
            onActivated: bar.workspace.showHome()

            Icon {
                anchors.centerIn: parent
                name: "library"
                size: 15
                color: homeTab.selected ? Theme.text : Theme.secondaryText
            }
        }

        Repeater {
            model: bar.workspace

            Row {
                id: entry
                required property int index
                required property string title
                required property string path
                readonly property bool selected: bar.workspace.currentIndex === index

                Rectangle {
                    // Hidden next to the selected tab, like browser tabs.
                    width: 1
                    height: 16
                    y: (bar.contentHeight - height) / 2
                    color: Theme.separator
                    visible: !entry.selected && bar.workspace.currentIndex !== entry.index - 1
                }

                Tab {
                    id: documentTab
                    width: bar.tabWidth
                    selected: entry.selected
                    fill: Theme.documentCanvas
                    tip: entry.path
                    onActivated: bar.workspace.currentIndex = entry.index
                    onMiddleClicked: bar.workspace.close(entry.index)
                    onContextMenuRequested: tabMenu.popup()

                    Row {
                        x: 10
                        width: parent.width - 16
                        height: parent.height
                        spacing: 6

                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "file-text"
                            size: 13
                            color: entry.selected ? Qt.alpha(Theme.documentText, 0.55) : Theme.secondaryText
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 13 - 18 - 2 * parent.spacing
                            text: entry.title
                            elide: Text.ElideMiddle
                            font.pixelSize: Theme.smallFontSize
                            font.weight: entry.selected ? Font.Medium : Font.Normal
                            color: entry.selected ? Theme.documentText : Theme.text
                        }
                        ChromeButton {
                            id: closeButton
                            anchors.verticalCenter: parent.verticalCenter
                            visible: documentTab.hovered || entry.selected
                            padding: 0
                            iconName: "x"
                            iconSize: 11
                            foreground: entry.selected ? Theme.documentText : Theme.text
                            tip: Shortcuts.tip(qsTr("Close Tab"), "Ctrl+W")
                            background: Rectangle {
                                implicitWidth: 18
                                implicitHeight: 18
                                radius: 5
                                color: closeButton.pressed ? Qt.alpha(closeButton.foreground, 0.14)
                                     : closeButton.hovered ? Qt.alpha(closeButton.foreground, 0.07) : "transparent"
                            }
                            onClicked: bar.workspace.close(entry.index)
                        }
                    }

                    Menu {
                        id: tabMenu
                        MenuItem { text: qsTr("Close Tab"); onTriggered: bar.workspace.close(entry.index) }
                        MenuItem {
                            text: qsTr("Show in %1").arg(Platform.fileManagerName)
                            onTriggered: Platform.revealInFileManager(entry.path)
                        }
                    }
                }
            }
        }

        Item { width: 4; height: 1 }

        ChromeButton {
            y: (bar.contentHeight - height) / 2
            iconName: "plus"
            iconSize: 15
            tip: Shortcuts.tip(qsTr("Open…"), "Ctrl+O")
            onClicked: bar.openRequested()
        }
    }

    ChromeButton {
        id: menuButton
        objectName: "appMenuButton"
        visible: bar.showsMenuButton
        anchors.right: parent.right
        anchors.rightMargin: 8
        y: bar.height - bar.tabHeight + (bar.contentHeight - height) / 2
        iconName: "menu"
        iconSize: 16
        tip: qsTr("Menu")
        onClicked: bar.menuRequested(menuButton)
    }

    // One tab: a rounded top with concave flares at the bottom that curve out into the
    // page area, filled when selected and faintly when hovered.
    component Tab: Item {
        id: tab

        property bool selected: false
        /// The colour of what the tab opens onto, which the selected tab shares.
        property color fill: Theme.canvas
        property string tip: ""
        readonly property bool hovered: hover.hovered
        default property alias content: contentArea.data

        signal activated()
        signal middleClicked()
        signal contextMenuRequested()

        height: bar.tabHeight

        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeWidth: -1
                fillColor: tab.selected ? tab.fill
                         : tab.hovered ? Qt.rgba(tab.fill.r, tab.fill.g, tab.fill.b, 0.45)
                         : "transparent"
                startX: -6; startY: tab.height
                PathQuad { x: 0; y: tab.height - 6; controlX: 0; controlY: tab.height }
                PathLine { x: 0; y: 8 }
                PathArc { x: 8; y: 0; radiusX: 8; radiusY: 8 }
                PathLine { x: tab.width - 8; y: 0 }
                PathArc { x: tab.width; y: 8; radiusX: 8; radiusY: 8 }
                PathLine { x: tab.width; y: tab.height - 6 }
                PathQuad { x: tab.width + 6; y: tab.height; controlX: tab.width; controlY: tab.height }
            }
        }

        Item {
            id: contentArea
            width: parent.width
            height: bar.contentHeight
        }

        HoverHandler { id: hover }
        TapHandler {
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
            onTapped: (point, button) => {
                if (button === Qt.MiddleButton)
                    tab.middleClicked()
                else if (button === Qt.RightButton)
                    tab.contextMenuRequested()
                else
                    tab.activated()
            }
        }
        ToolTip.visible: tip !== "" && hover.hovered
        ToolTip.delay: 800
        ToolTip.text: tip
    }
}
