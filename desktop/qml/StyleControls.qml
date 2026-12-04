// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls.Basic
import NoteIt

// Thickness (presets or any value), opacity and, for areas, outline and fill: in a tool's style
// popup and in a selected annotation's bar. Shows the values given; reports choices
// through the signals (a slider when it's let go, so a drag is one change).
Column {
    id: controls

    property bool showsWidth: false
    /// An area's: whether it has an outline and a fill (one of them, at least).
    property bool showsFill: false
    property bool outlined: true
    property real lineWidth: 1
    property real annotationOpacity: 1
    property bool filled: false
    property real fillOpacity: 0.5

    signal widthChosen(real width)
    signal opacityChosen(real opacity)
    signal outlineChosen(bool outlined)
    signal fillChosen(bool filled)
    signal fillOpacityChosen(real opacity)

    readonly property var widthPresets: [1, 2, 4, 8]
    readonly property real minimumWidth: 0.25
    readonly property real maximumWidth: 50

    spacing: 8

    function formatWidth(width) {
        return Number(width.toFixed(2)).toString()
    }

    Caption { visible: controls.showsWidth && controls.outlined; text: qsTr("THICKNESS") }
    Row {
        visible: controls.showsWidth && controls.outlined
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

    Caption { text: qsTr("OPACITY") }
    PercentSlider {
        objectName: "opacity"
        value: controls.annotationOpacity
        onChosen: value => controls.opacityChosen(value)
    }

    Caption { visible: controls.showsFill; text: qsTr("AREA") }
    // An area keeps an outline or a fill: the last one on can't be turned off.
    ToggleSwitch {
        objectName: "outline"
        visible: controls.showsFill
        enabled: !controls.outlined || controls.filled
        width: 200
        text: qsTr("Outline")
        checked: controls.outlined
        onToggled: controls.outlineChosen(checked)
    }
    ToggleSwitch {
        objectName: "fill"
        visible: controls.showsFill
        enabled: !controls.filled || controls.outlined
        width: 200
        text: qsTr("Fill")
        checked: controls.filled
        onToggled: controls.fillChosen(checked)
    }
    PercentSlider {
        objectName: "fillOpacity"
        visible: controls.showsFill
        enabled: controls.filled
        opacity: enabled ? 1 : 0.4
        value: controls.fillOpacity
        onChosen: value => controls.fillOpacityChosen(value)
    }

    component Caption: Text {
        font.pixelSize: Theme.captionFontSize
        font.weight: Font.DemiBold
        color: Theme.secondaryText
    }

    // 5–100%, with the value beside it. `chosen` when let go, or on each key press.
    component PercentSlider: Row {
        id: row
        property real value: 1
        signal chosen(real value)
        spacing: 8

        Slider {
            id: slider
            // What the drag reached, reported when it's let go.
            property real reached: row.value
            width: 150
            height: 22
            from: 0.05
            to: 1
            stepSize: 0.05
            snapMode: Slider.SnapAlways
            focusPolicy: Qt.NoFocus
            onMoved: {
                reached = value
                if (!pressed)
                    row.chosen(value)
            }
            onPressedChanged: {
                if (pressed)
                    reached = value
                else if (Math.abs(reached - row.value) > 0.001)
                    row.chosen(reached)
            }
            // Follows the value given, except during a drag.
            Binding on value {
                when: !slider.pressed
                value: row.value
            }
            background: Rectangle {
                x: slider.leftPadding
                y: slider.topPadding + slider.availableHeight / 2 - height / 2
                width: slider.availableWidth
                height: 4
                radius: 2
                color: Theme.pressed
                Rectangle {
                    width: slider.visualPosition * parent.width
                    height: parent.height
                    radius: 2
                    color: Theme.accent
                }
            }
            handle: Rectangle {
                x: slider.leftPadding + slider.visualPosition * (slider.availableWidth - width)
                y: slider.topPadding + slider.availableHeight / 2 - height / 2
                width: 16
                height: 16
                radius: 8
                color: "white"
                border.width: 0.5
                border.color: Qt.rgba(0, 0, 0, 0.25)
            }
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: 34
            horizontalAlignment: Text.AlignRight
            text: qsTr("%1%").arg(Math.round(slider.value * 100))
            font.pixelSize: Theme.smallFontSize
            font.features: { "tnum": 1 }
            color: Theme.text
        }
    }
}
