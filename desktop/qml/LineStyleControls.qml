// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Shapes
import NoteIt

// A line's thickness (presets or any value), dashes and opacity: for a drawing or an
// area's outline, in the toolbar and in a selected annotation's bar. Shows the values given;
// reports choices through the signals (a slider when it's let go, so a drag is one change).
Column {
    id: controls

    property real lineWidth: 1
    /// "solid", "dashed" or "dotted".
    property string dash: "solid"
    property real annotationOpacity: 1

    signal widthChosen(real width)
    signal dashChosen(string dash)
    signal opacityChosen(real opacity)

    readonly property var widthPresets: [1, 2, 4, 8]
    readonly property real minimumWidth: 0.25
    readonly property real maximumWidth: 50

    spacing: 8

    function formatWidth(width) {
        return Number(width.toFixed(2)).toString()
    }

    Caption { text: qsTr("THICKNESS") }
    Row {
        spacing: 4
        Repeater {
            model: controls.widthPresets
            ChromeButton {
                required property real modelData
                objectName: "width-" + modelData
                active: Math.abs(controls.lineWidth - modelData) < 0.01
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
                onClicked: controls.widthChosen(modelData)
            }
        }
        Item { width: 4; height: 1 }
        // Any other width.
        TextField {
            id: widthField
            objectName: "customWidth"
            width: 46
            height: 24
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignRight
            rightPadding: 20
            leftPadding: 4
            topPadding: 0
            bottomPadding: 0
            font.pixelSize: Theme.smallFontSize
            font.features: { "tnum": 1 }
            color: Theme.text
            selectByMouse: true
            validator: DoubleValidator {
                bottom: controls.minimumWidth
                top: controls.maximumWidth
                decimals: 2
                notation: DoubleValidator.StandardNotation
                locale: "C"
            }
            text: controls.formatWidth(controls.lineWidth)
            ToolTip.visible: hovered && !activeFocus
            ToolTip.delay: 600
            ToolTip.text: qsTr("Any thickness from %1 to %2 pt").arg(controls.minimumWidth).arg(controls.maximumWidth)
            background: Rectangle {
                radius: 4
                color: Theme.field
                border.color: widthField.activeFocus ? Theme.accent : Theme.separator
            }
            Text {
                anchors.right: parent.right
                anchors.rightMargin: 5
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("pt")
                font.pixelSize: Theme.captionFontSize
                color: Theme.secondaryText
            }
            function commit() {
                const width = parseFloat(text.replace(",", "."))
                if (!isNaN(width) && width >= controls.minimumWidth && width <= controls.maximumWidth
                        && Math.abs(width - controls.lineWidth) >= 0.01)
                    controls.widthChosen(width)
                text = Qt.binding(() => controls.formatWidth(controls.lineWidth))
            }
            onAccepted: { commit(); focus = false }
            onEditingFinished: commit()
        }
    }

    Caption { text: qsTr("STYLE") }
    Row {
        spacing: 4
        Repeater {
            model: [{ name: "solid", title: qsTr("Solid") }, { name: "dashed", title: qsTr("Dashed") },
                    { name: "dotted", title: qsTr("Dotted") }]
            ChromeButton {
                required property var modelData
                objectName: "dash-" + modelData.name
                active: controls.dash === modelData.name
                tip: modelData.title
                // The pattern drawn at 2 pt, as the line gets it (in units of the width).
                contentItem: Shape {
                    implicitWidth: 34
                    implicitHeight: 20
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: Theme.text
                        strokeWidth: 2
                        fillColor: "transparent"
                        capStyle: ShapePath.FlatCap
                        strokeStyle: modelData.name === "solid" ? ShapePath.SolidLine : ShapePath.DashLine
                        dashPattern: modelData.name === "dashed" ? [3, 3] : [1, 2]
                        startX: 3
                        startY: 10
                        PathLine { x: 31; y: 10 }
                    }
                }
                onClicked: controls.dashChosen(modelData.name)
            }
        }
    }

    Caption { text: qsTr("OPACITY") }
    PercentSlider {
        objectName: "opacity"
        value: controls.annotationOpacity
        onChosen: value => controls.opacityChosen(value)
    }
}
