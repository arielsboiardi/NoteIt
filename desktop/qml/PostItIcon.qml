// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes

// A small post-it in an annotation's colour: a square with a folded bottom-right corner
// and two lines of writing. Like PostItIcon in the Apple app. With `symbol` (an icon
// name), a rounded tile in the colour with that symbol instead: a caret's marker.
Item {
    id: icon

    property color color: "#ffd11a"
    property real size: 18
    property string symbol: ""
    readonly property real fold: size * 0.3
    readonly property bool postIt: symbol === ""

    width: size
    height: size

    RectangularShadow {
        anchors.fill: parent
        radius: icon.postIt ? 0 : icon.size / 4
        offset.y: 1
        blur: 3
        color: Qt.rgba(0, 0, 0, 0.25)
    }
    Shape {
        visible: icon.postIt
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: Qt.alpha(icon.color, 0.9)
            strokeColor: Qt.rgba(0, 0, 0, 0.25)
            strokeWidth: 0.5
            startX: 0; startY: 0
            PathLine { x: icon.size; y: 0 }
            PathLine { x: icon.size; y: icon.size - icon.fold }
            PathLine { x: icon.size - icon.fold; y: icon.size }
            PathLine { x: 0; y: icon.size }
            PathLine { x: 0; y: 0 }
        }
        ShapePath {
            fillColor: Qt.rgba(0, 0, 0, 0.18)
            strokeColor: "transparent"
            startX: icon.size - icon.fold; startY: icon.size
            PathLine { x: icon.size - icon.fold; y: icon.size - icon.fold }
            PathLine { x: icon.size; y: icon.size - icon.fold }
            PathLine { x: icon.size - icon.fold; y: icon.size }
        }
    }
    Rectangle {
        visible: !icon.postIt
        anchors.fill: parent
        radius: icon.size / 4
        color: icon.color
        border.color: Qt.rgba(0, 0, 0, 0.25)
        border.width: 0.5
        Icon {
            anchors.centerIn: parent
            size: icon.size * 0.75
            name: icon.symbol
            color: "white"
        }
    }
    Repeater {
        model: icon.postIt ? [0.55, 0.4] : []
        Rectangle {
            required property real modelData
            required property int index
            x: icon.size * 0.2
            y: icon.size * 0.28 + index * (1.2 + icon.size * 0.14)
            width: icon.size * modelData
            height: 1.2
            radius: 0.6
            color: Qt.rgba(0, 0, 0, 0.35)
        }
    }
}
