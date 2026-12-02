// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

// A soft fade from the canvas colour under the toolbar, so pages scrolling up under the
// floating islands fade out instead of running into them. Lets clicks through.
Rectangle {
    property color base: Theme.canvas
    enabled: false
    gradient: Gradient {
        GradientStop { position: 0.0; color: Qt.rgba(base.r, base.g, base.b, 1) }
        GradientStop { position: 0.3; color: Qt.rgba(base.r, base.g, base.b, 0.85) }
        GradientStop { position: 0.65; color: Qt.rgba(base.r, base.g, base.b, 0.45) }
        GradientStop { position: 1.0; color: Qt.rgba(base.r, base.g, base.b, 0) }
    }
}
