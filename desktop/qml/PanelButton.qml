// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls.Basic
import NoteIt

// A button that opens a panel of settings under it, or over it when there's no room below.
ChromeButton {
    id: button

    /// The panel's contents.
    property alias content: panel.contentItem
    property alias panel: panel
    property string panelName: ""

    active: panel.visible
    ToolTip.visible: tip !== "" && hovered && !pressed && !panel.visible
    onClicked: panel.visible ? panel.close() : panel.open()

    Popup {
        id: panel
        objectName: button.panelName
        x: (button.width - width) / 2
        padding: 14
        property real buttonTop: 0
        readonly property real below: button.height + 8
        y: buttonTop + below + height <= button.Window.height - 8 ? below : -height - 8
        onAboutToShow: buttonTop = button.mapToItem(null, 0, 0).y
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
        background: Rectangle {
            radius: 10
            color: Theme.island
            border.color: Theme.islandEdge
            border.width: 0.5
        }
    }
}
