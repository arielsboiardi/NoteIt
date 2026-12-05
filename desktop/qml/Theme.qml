// SPDX-License-Identifier: GPL-3.0-or-later
pragma Singleton
import QtQuick

// The colours and measurements of the Apple app's Theme.swift: the canvas fills the
// window and the controls float on it as rounded "islands".
QtObject {
    readonly property bool dark: Qt.styleHints.colorScheme === Qt.ColorScheme.Dark

    readonly property color canvas: dark ? "#1e1e1e" : "#e3e3e6"
    /// Around the pages of a document: a shade off the paper of the page colours in use
    /// (darker for light styles, lighter for dark ones), or the canvas for Normal.
    readonly property color documentCanvas: {
        const style = AppSettings.pageAppearances.find(a => a.id === AppSettings.pageAppearance)
        return style && style.canvas !== "" ? style.canvas : canvas
    }
    /// Text and icons on the document canvas (the selected document tab).
    readonly property color documentText: AppSettings.pageAppearance === "normal" ? text
        : darkPages ? "#f2f2f2" : "#1d1d1f"

    /// The page's paper in the page colours in use, shown while a page draws.
    readonly property color paper: {
        const style = AppSettings.pageAppearances.find(a => a.id === AppSettings.pageAppearance)
        return style ? style.paper : "#ffffff"
    }
    /// The dark page colours turn the paper's edge into a light glow; it's left out there.
    readonly property bool darkPages: ["dark", "night", "solarizedDark"].includes(AppSettings.pageAppearance)

    /// Behind the tabs: a shade darker than the canvas, which the selected tab shares.
    readonly property color tabStrip: dark ? "#151515" : "#d3d3d6"
    readonly property color bar: dark ? "#323232" : "#ececec"
    readonly property color field: dark ? "#1e1e1e" : "#ffffff"
    readonly property color island: dark ? "#333333" : "#f3f5f7"
    /// How opaque the chrome over the pages is: pages scrolled under it show through
    /// faintly. Menus and popups stay opaque.
    readonly property real islandOpacity: 0.92  // islands, sidebar
    readonly property real tabBarOpacity: 0.97  // top menu bar
    readonly property color islandEdge: dark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.16)
    readonly property color islandShadow: dark ? Qt.rgba(0, 0, 0, 0.45) : Qt.rgba(0, 0, 0, 0.16)
    readonly property color paperEdge: dark ? Qt.rgba(0, 0, 0, 0.5) : Qt.rgba(0, 0, 0, 0.12)

    readonly property color text: dark ? "#f2f2f2" : "#1d1d1f"
    readonly property color secondaryText: dark ? Qt.rgba(1, 1, 1, 0.55) : Qt.rgba(0, 0, 0, 0.5)
    readonly property color tertiaryText: dark ? Qt.rgba(1, 1, 1, 0.3) : Qt.rgba(0, 0, 0, 0.26)
    readonly property color accent: dark ? "#0a84ff" : "#007aff"
    readonly property color warning: "#ff9500"
    readonly property color danger: "#d70015"

    readonly property color separator: Qt.rgba(text.r, text.g, text.b, 0.12)
    readonly property color hover: Qt.rgba(text.r, text.g, text.b, 0.07)
    readonly property color pressed: Qt.rgba(text.r, text.g, text.b, 0.14)
    readonly property color selection: Qt.rgba(accent.r, accent.g, accent.b, 0.15)
    /// Selected text on a page (always over white paper, so the same in dark mode).
    readonly property color textSelection: Qt.rgba(0, 0.48, 1, 0.28)
    readonly property color searchHit: Qt.rgba(1, 0.84, 0, 0.5)
    readonly property color searchCurrent: Qt.rgba(1, 0.55, 0, 0.6)

    readonly property real islandRadius: 12
    /// Space between islands and the window edges, and between neighbouring islands.
    readonly property real islandMargin: 14
    readonly property real pageSpacing: 12

    readonly property int fontSize: 14
    readonly property int smallFontSize: 13
    readonly property int captionFontSize: 11

    /// The preset annotation colours (MarkupColor in the Apple app).
    readonly property var markupColors: [
        { name: "yellow", title: qsTr("Yellow"), color: "#ffd11a" },
        { name: "green", title: qsTr("Green"), color: "#4dcc59" },
        { name: "blue", title: qsTr("Blue"), color: "#3385fa" },
        { name: "pink", title: qsTr("Pink"), color: "#fa66b8" },
        { name: "red", title: qsTr("Red"), color: "#eb3833" }
    ]
    /// Text: dark enough to read on the page.
    readonly property var textColors: [
        { name: "black", title: qsTr("Black"), color: "#000000" },
        { name: "red", title: qsTr("Red"), color: "#d91f1a" },
        { name: "blue", title: qsTr("Blue"), color: "#1a52d9" },
        { name: "green", title: qsTr("Green"), color: "#1a8533" }
    ]
    /// A text box's background: light enough for text on it.
    readonly property var textBackgrounds: [
        { name: "white", title: qsTr("White"), color: "#ffffff" },
        { name: "yellow", title: qsTr("Yellow"), color: "#fff29e" },
        { name: "green", title: qsTr("Green"), color: "#d1f2cc" },
        { name: "blue", title: qsTr("Blue"), color: "#cce3ff" },
        { name: "pink", title: qsTr("Pink"), color: "#ffd9eb" }
    ]
    /// The colours offered for an annotation of `kind` (or made by that tool).
    function colorsFor(kind) { return kind === "text" ? textColors : markupColors }
}
