// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

// A Lucide icon (see icons/), tinted with `color`.
Image {
    id: icon

    property string name
    property color color: Theme.text
    property real size: 16

    width: size
    height: size
    sourceSize: Qt.size(Math.ceil(size * Screen.devicePixelRatio), Math.ceil(size * Screen.devicePixelRatio))
    source: name !== "" ? "image://icon/" + name + "/" + String(color).substring(1) : ""
    fillMode: Image.PreserveAspectFit
    smooth: true
}
