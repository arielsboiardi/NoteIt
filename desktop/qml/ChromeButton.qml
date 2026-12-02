// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls.Basic

// Borderless icon and/or text button with hover, pressed and active states, like
// ChromeButtonStyle in the Apple app.
AbstractButton {
    id: button

    property bool active: false
    property string tip: ""
    property string iconName: ""
    property real iconSize: 16
    property int fontSize: Theme.fontSize
    property color foreground: active ? Theme.accent : Theme.text

    padding: 8
    topPadding: 5
    bottomPadding: 5
    focusPolicy: Qt.NoFocus
    hoverEnabled: true

    ToolTip.visible: tip !== "" && hovered && !pressed
    ToolTip.delay: 600
    ToolTip.text: tip

    contentItem: Row {
        spacing: 6
        opacity: button.enabled ? 1 : 0.35

        Icon {
            anchors.verticalCenter: parent.verticalCenter
            visible: button.iconName !== ""
            name: button.iconName
            size: button.iconSize
            color: button.foreground
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: button.text !== ""
            text: button.text
            font.pixelSize: button.fontSize
            color: button.foreground
        }
    }

    background: Rectangle {
        implicitWidth: 28
        implicitHeight: 28
        radius: 6
        color: button.pressed ? Theme.pressed
             : button.active ? Theme.selection
             : button.hovered && button.enabled ? Theme.hover
             : "transparent"
    }
}
