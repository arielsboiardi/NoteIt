// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

// An icon, a title and a short message, centred: for empty lists.
Column {
    id: panel

    property string iconName
    property string title
    property string message

    spacing: 8
    padding: 20

    Icon {
        anchors.horizontalCenter: parent.horizontalCenter
        name: panel.iconName
        size: 28
        color: Theme.tertiaryText
    }
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        text: panel.title
        font.pixelSize: Theme.fontSize
        font.weight: Font.DemiBold
        color: Theme.text
    }
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(implicitWidth, (panel.parent ? panel.parent.width : 300) - 2 * panel.padding)
        text: panel.message
        wrapMode: Text.Wrap
        horizontalAlignment: Text.AlignHCenter
        font.pixelSize: 12
        color: Theme.secondaryText
    }
}
