// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls.Basic
import NoteIt

// An area's outline and fill: two icons that turn them on and off (an area keeps one of
// them, so the last one on stays on), then the settings of those that are on: the
// outline's line style, the fill's opacity. In the Area tool's menu and in a selected
// area's bar. As AreaParts in the Apple app.
Column {
    id: parts

    property bool outlined: true
    property bool filled: false
    property real lineWidth: 2
    property string dash: "solid"
    property real annotationOpacity: 1
    property real fillOpacity: 0.5

    signal outlineChosen(bool outlined)
    signal fillChosen(bool filled)
    signal widthChosen(real width)
    signal dashChosen(string dash)
    signal opacityChosen(real opacity)
    signal fillOpacityChosen(real opacity)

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
        Caption { text: qsTr("OPACITY") }
        PercentSlider {
            objectName: "fillOpacity"
            value: parts.fillOpacity
            onChosen: value => parts.fillOpacityChosen(value)
        }
    }
}
