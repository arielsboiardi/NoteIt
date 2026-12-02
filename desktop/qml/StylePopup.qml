// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls.Basic
import NoteIt

// A tool's colour (preset dots) and, for the pen and area tools, its line width.
Popup {
    id: popup

    property string tool
    property string title
    readonly property var style: AppSettings.toolStylesJson, AppSettings.toolStyle(tool)
    readonly property bool usesWidth: tool === "ink" || tool === "area"

    padding: 14
    background: Rectangle {
        radius: 10
        color: Theme.island
        border.color: Theme.islandEdge
        border.width: 0.5
    }

    contentItem: Column {
        spacing: 12

        Text {
            text: qsTr("%1 COLOUR").arg(popup.title.toUpperCase())
            font.pixelSize: Theme.captionFontSize
            font.weight: Font.DemiBold
            color: Theme.secondaryText
        }
        Row {
            spacing: 10
            Repeater {
                model: Theme.markupColors
                AbstractButton {
                    required property var modelData
                    width: 24
                    height: 24
                    hoverEnabled: true
                    ToolTip.visible: hovered
                    ToolTip.delay: 600
                    ToolTip.text: modelData.title
                    contentItem: Item {
                        Rectangle {
                            anchors.centerIn: parent
                            width: 18
                            height: 18
                            radius: 9
                            color: modelData.color
                            border.color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.15)
                            border.width: 0.5
                        }
                        Rectangle {
                            anchors.centerIn: parent
                            width: 24
                            height: 24
                            radius: 12
                            color: "transparent"
                            border.color: Theme.accent
                            border.width: 2
                            visible: String(popup.style.color).toLowerCase() === String(modelData.color).toLowerCase()
                        }
                    }
                    background: null
                    onClicked: AppSettings.setToolStyle(popup.tool, { color: modelData.color })
                }
            }
        }

        Text {
            visible: popup.usesWidth
            text: qsTr("THICKNESS")
            font.pixelSize: Theme.captionFontSize
            font.weight: Font.DemiBold
            color: Theme.secondaryText
        }
        Row {
            visible: popup.usesWidth
            spacing: 4
            Repeater {
                model: [1, 2, 4, 8]
                ChromeButton {
                    required property int modelData
                    active: popup.style.width === modelData
                    tip: qsTr("%1 pt").arg(modelData)
                    contentItem: Item {
                        implicitWidth: 24
                        implicitHeight: 24
                        Rectangle {
                            anchors.centerIn: parent
                            width: 3 + modelData
                            height: width
                            radius: width / 2
                            color: Theme.text
                        }
                    }
                    onClicked: AppSettings.setToolStyle(popup.tool, { width: modelData })
                }
            }
        }
    }
}
