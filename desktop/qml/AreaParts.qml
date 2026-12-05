// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls.Basic
import NoteIt

// An area's outline and fill: two icons that turn them on and off (an area keeps one of
// them, so the last one on stays on), then the settings of those that are on: the
// outline's line style, the fill's colour (beside an outline) and opacity. In the Area tool's menu and in a selected
// area's bar. As AreaParts in the Apple app.
Column {
    id: parts

    property bool outlined: true
    property bool filled: false
    property real lineWidth: 2
    property string dash: "solid"
    property real annotationOpacity: 1
    property real fillOpacity: 0.5
    /// The fill's own colour; "": the outline's, changing with it.
    property string fillColor: ""
    property color outlineColor: "black"
    readonly property color shownFill: fillColor !== "" ? fillColor : outlineColor

    signal outlineChosen(bool outlined)
    signal fillChosen(bool filled)
    signal widthChosen(real width)
    signal dashChosen(string dash)
    signal opacityChosen(real opacity)
    signal fillOpacityChosen(real opacity)
    /// "" links the fill to the outline's colour again.
    signal fillColorChosen(string fillColor)

    spacing: 12

    Row {
        spacing: 4
        ChromeButton {
            objectName: "outline"
            iconName: "square-dashed"
            active: parts.outlined
            tip: parts.outlined ? qsTr("Outline: on") : qsTr("Outline: off")
            onClicked: if (!parts.outlined || parts.filled) parts.outlineChosen(!parts.outlined)
        }
        ChromeButton {
            objectName: "fill"
            iconName: "square-filled"
            active: parts.filled
            tip: parts.filled ? qsTr("Fill: on") : qsTr("Fill: off")
            onClicked: if (!parts.filled || parts.outlined) parts.fillChosen(!parts.filled)
        }
    }

    Column {
        visible: parts.outlined
        spacing: 8
        Caption { text: qsTr("OUTLINE"); color: Theme.text }
        LineStyleControls {
            objectName: "outlineStyle"
            lineWidth: parts.lineWidth
            dash: parts.dash
            annotationOpacity: parts.annotationOpacity
            onWidthChosen: width => parts.widthChosen(width)
            onDashChosen: dash => parts.dashChosen(dash)
            onOpacityChosen: opacity => parts.opacityChosen(opacity)
        }
    }

    Column {
        visible: parts.filled
        spacing: 8
        Caption { text: qsTr("FILL"); color: Theme.text }
        // Its own colour only beside an outline; alone, the main colour is its colour.
        Caption { text: qsTr("COLOUR"); visible: parts.outlined }
        Row {
            visible: parts.outlined
            spacing: 6
            ChromeButton {
                objectName: "fillSameAsOutline"
                iconName: "link"
                active: parts.fillColor === ""
                tip: qsTr("Same as the outline")
                onClicked: parts.fillColorChosen("")
            }
            Repeater {
                model: Theme.markupColors
                AbstractButton {
                    required property var modelData
                    objectName: "fill-" + modelData.name
                    anchors.verticalCenter: parent.verticalCenter
                    width: 22
                    height: 22
                    hoverEnabled: true
                    ToolTip.visible: hovered
                    ToolTip.delay: 600
                    ToolTip.text: modelData.title
                    background: null
                    contentItem: Item {
                        Rectangle {
                            anchors.centerIn: parent
                            width: 15
                            height: 15
                            radius: 7.5
                            color: modelData.color
                            border.color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.15)
                            border.width: 0.5
                        }
                        Rectangle {
                            anchors.centerIn: parent
                            width: 22
                            height: 22
                            radius: 11
                            color: "transparent"
                            border.color: Theme.accent
                            border.width: 2
                            visible: parts.sameColour(parts.shownFill, modelData.color)
                        }
                    }
                    onClicked: parts.pickFill(modelData.color)
                }
            }
            ColorWell {
                objectName: "fillCustomColour"
                anchors.verticalCenter: parent.verticalCenter
                size: 15
                isSelected: !Theme.markupColors.some(c => parts.sameColour(parts.shownFill, c.color))
                selectedColor: parts.shownFill
                onChosen: color => parts.pickFill(Qt.rgba(color.r, color.g, color.b, 1))
            }
        }
        Caption { text: qsTr("OPACITY") }
        PercentSlider {
            objectName: "fillOpacity"
            value: parts.fillOpacity
            onChosen: value => parts.fillOpacityChosen(value)
        }
    }

    function sameColour(a, b) {
        const x = Qt.color(a), y = Qt.color(b)
        return Math.abs(x.r - y.r) < 0.004 && Math.abs(x.g - y.g) < 0.004 && Math.abs(x.b - y.b) < 0.004
    }
    /// The outline's colour links the fill again.
    function pickFill(colour) {
        fillColorChosen(sameColour(colour, outlineColor) ? "" : Qt.color(colour).toString())
    }
}
