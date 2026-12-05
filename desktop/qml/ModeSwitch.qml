// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls.Basic
import NoteIt

// "View" and "Annotate". The selected mode shows its tools next to its name; a pill
// slides between the two.
Item {
    id: modeSwitch

    required property DocumentPane pane
    property bool tight: false

    /// The Area tool's menu: outline and fill turned on or off ({ outline, fill }) or set
    /// up, and the tool picked.
    function chooseAreaStyle(changes) {
        const style = Object.assign({}, AppSettings.toolStyle("area"), changes)
        // Not both off: the last one on stays on.
        if (style.outline === false && !style.fill)
            return
        AppSettings.setToolStyle("area", changes)
        if (pane.tool !== "area")
            pane.selectTool("area")
    }

    implicitWidth: row.implicitWidth
    implicitHeight: 34

    Rectangle {
        id: pill
        readonly property Item target: modeSwitch.pane.mode === "view" ? viewSegment : annotateSegment
        x: target.x
        width: target.width
        height: parent.height
        radius: 8
        color: Theme.hover
        Behavior on x { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
        Behavior on width { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
    }

    Row {
        id: row
        height: parent.height

        Segment {
            id: viewSegment
            mode: "view"
            title: qsTr("View")

            ChromeButton {
                iconName: "mouse-pointer-2"
                active: modeSwitch.pane.tool === "select"
                tip: qsTr("Select: select text and annotations")
                onClicked: modeSwitch.pane.selectTool("select")
            }
            SplitButton {
                iconName: "hand"
                active: modeSwitch.pane.tool === "hand"
                tip: qsTr("Hand: drag to move the page")
                onClicked: modeSwitch.pane.selectTool("hand")

                MenuItem {
                    text: qsTr("Select Text Under the Pointer")
                    checkable: true
                    checked: AppSettings.handSelectsText
                    onTriggered: AppSettings.handSelectsText = checked
                }
                MenuItem {
                    text: qsTr("Select Annotations")
                    checkable: true
                    checked: AppSettings.handSelectsAnnotations
                    onTriggered: AppSettings.handSelectsAnnotations = checked
                }
            }
            SplitButton {
                iconName: "zoom-in"
                active: modeSwitch.pane.loupeVisible
                tip: Shortcuts.tip(qsTr("Loupe: magnify around the pointer"), Shortcuts.loupe)
                onClicked: modeSwitch.pane.loupeVisible = !modeSwitch.pane.loupeVisible

                MenuItem {
                    text: qsTr("Show Loupe")
                    checkable: true
                    checked: modeSwitch.pane.loupeVisible
                    onTriggered: modeSwitch.pane.loupeVisible = checked
                }
                MenuSeparator {}
                Repeater {
                    model: AppSettings.loupeShapes
                    MenuItem {
                        required property var modelData
                        text: modelData.title
                        checkable: true
                        checked: AppSettings.loupeShape === modelData.id
                        onTriggered: {
                            AppSettings.loupeShape = modelData.id
                            modeSwitch.pane.loupeVisible = true
                        }
                    }
                }
                MenuSeparator {}
                Repeater {
                    model: AppSettings.loupeMagnifications
                    MenuItem {
                        required property real modelData
                        text: modelData + "×"
                        checkable: true
                        checked: AppSettings.loupeMagnification === modelData
                        onTriggered: {
                            AppSettings.loupeMagnification = modelData
                            modeSwitch.pane.loupeVisible = true
                        }
                    }
                }
            }
            SplitButton {
                objectName: "pageColoursButton"
                iconName: "contrast"
                active: AppSettings.pageAppearance !== "normal"
                tip: Shortcuts.tip(qsTr("Page colours: dark, sepia, solarized"), Shortcuts.pageColours)
                onClicked: AppSettings.togglePageAppearance()

                Repeater {
                    model: AppSettings.pageAppearances
                    MenuItem {
                        required property var modelData
                        text: modelData.title
                        checkable: true
                        checked: AppSettings.pageAppearance === modelData.id
                        onTriggered: AppSettings.setPageAppearance(modelData.id)
                    }
                }
            }
        }

        Segment {
            id: annotateSegment
            mode: "annotate"
            title: qsTr("Annotate")

            Repeater {
                model: modeSwitch.pane.annotateTools
                Loader {
                    id: toolLoader
                    required property var modelData
                    required property int index
                    // The Pen has a choice of stroke: freehand, or a Line through points; the
                    // Area tool, of an outline or a filled area.
                    sourceComponent: modelData.id === "ink" ? penButton
                                   : modelData.id === "area" ? areaButton : toolButton

                    Component {
                        id: toolButton
                        ChromeButton {
                            iconName: toolLoader.modelData.icon
                            active: modeSwitch.pane.tool === toolLoader.modelData.id
                            tip: Shortcuts.tip(toolLoader.modelData.title, Shortcuts.tool(toolLoader.index + 1))
                            onClicked: modeSwitch.pane.selectTool(toolLoader.modelData.id)
                        }
                    }
                    Component {
                        id: areaButton
                        // The Area tool, showing whether it draws an outline, a fill or both;
                        // its ▾ turns them on and off and sets them, as in a selected area's bar.
                        Row {
                            id: areaSplit
                            objectName: "areaButton"
                            readonly property var style: AppSettings.toolStylesJson, AppSettings.toolStyle("area")
                            readonly property bool fills: !!style.fill
                            readonly property bool outlines: style.outline !== false || !fills
                            spacing: 0
                            ChromeButton {
                                leftPadding: 6
                                rightPadding: 4
                                iconName: !areaSplit.fills ? toolLoader.modelData.icon
                                        : areaSplit.outlines ? "square-dashed-filled" : "square-filled"
                                active: modeSwitch.pane.tool === "area"
                                tip: Shortcuts.tip(areaSplit.fills ? qsTr("Area: drag to mark and fill an area")
                                                                   : qsTr("Area: drag to outline an area"),
                                                   Shortcuts.tool(toolLoader.index + 1))
                                onClicked: modeSwitch.pane.selectTool("area")
                            }
                            PanelButton {
                                id: areaChevron
                                objectName: "areaOptions"
                                panelName: "areaPanel"
                                leftPadding: 2
                                rightPadding: 2
                                iconName: "chevron-down"
                                iconSize: 10
                                foreground: Theme.secondaryText
                                tip: qsTr("Outline and fill")
                                background: Rectangle {
                                    implicitWidth: 13
                                    implicitHeight: 28
                                    radius: 5
                                    color: areaChevron.pressed || areaChevron.panel.visible ? Theme.pressed
                                         : areaChevron.hovered ? Theme.hover : "transparent"
                                }
                                content: AreaParts {
                                    objectName: "areaParts"
                                    outlined: areaSplit.outlines
                                    filled: areaSplit.fills
                                    lineWidth: areaSplit.style.width
                                    dash: areaSplit.style.dash || "solid"
                                    annotationOpacity: areaSplit.style.opacity
                                    fillOpacity: areaSplit.style.fillOpacity !== undefined ? areaSplit.style.fillOpacity : 0.5
                                    onOutlineChosen: outlined => modeSwitch.chooseAreaStyle({ outline: outlined })
                                    onFillChosen: filled => modeSwitch.chooseAreaStyle({ fill: filled })
                                    onWidthChosen: width => modeSwitch.chooseAreaStyle({ width: width })
                                    onDashChosen: dash => modeSwitch.chooseAreaStyle({ dash: dash })
                                    onOpacityChosen: opacity => modeSwitch.chooseAreaStyle({ opacity: opacity })
                                    onFillOpacityChosen: opacity => modeSwitch.chooseAreaStyle({ fillOpacity: opacity })
                                    fillColor: areaSplit.style.fillColor || ""
                                    outlineColor: areaSplit.style.color
                                    onFillColorChosen: fill => modeSwitch.chooseAreaStyle({ fillColor: fill })
                                }
                            }
                        }
                    }
                    Component {
                        id: penButton
                        SplitButton {
                            objectName: "penButton"
                            readonly property bool lines: AppSettings.penStroke === "line"
                            iconName: lines ? "spline" : toolLoader.modelData.icon
                            active: modeSwitch.pane.tool === "ink"
                            tip: Shortcuts.tip(lines ? qsTr("Pen: click to place points; double-click or press Return to finish. Drag a point to move it")
                                                     : qsTr("Pen: drag to draw"),
                                               Shortcuts.tool(toolLoader.index + 1))
                            onClicked: modeSwitch.pane.selectTool("ink")

                            MenuItem {
                                text: qsTr("Freehand")
                                checkable: true
                                checked: AppSettings.penStroke === "freehand"
                                onTriggered: {
                                    AppSettings.penStroke = "freehand"
                                    if (modeSwitch.pane.tool !== "ink")
                                        modeSwitch.pane.selectTool("ink")
                                }
                            }
                            MenuItem {
                                text: qsTr("Line")
                                checkable: true
                                checked: AppSettings.penStroke === "line"
                                onTriggered: {
                                    AppSettings.penStroke = "line"
                                    if (modeSwitch.pane.tool !== "ink")
                                        modeSwitch.pane.selectTool("ink")
                                }
                            }
                        }
                    }
                }
            }

            ChromeButton {
                id: colourButton
                readonly property string styleTool: modeSwitch.pane.isAnnotateTool(modeSwitch.pane.tool)
                    ? modeSwitch.pane.tool : "highlight"
                // Re-read when the stored styles change.
                readonly property var style: AppSettings.toolStylesJson, AppSettings.toolStyle(styleTool)
                tip: qsTr("Colour")
                contentItem: Item {
                    implicitWidth: 16
                    implicitHeight: 16
                    Rectangle {
                        anchors.centerIn: parent
                        width: 14
                        height: 14
                        radius: 7
                        // With its opacity, for marks and notes (part of their colour).
                        color: {
                            const c = Qt.color(colourButton.style.color)
                            return colourButton.styleTool === "ink" || colourButton.styleTool === "area"
                                ? c : Qt.rgba(c.r, c.g, c.b, colourButton.style.opacity)
                        }
                        border.color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.2)
                        border.width: 0.5
                    }
                }
                onClicked: stylePopup.open()

                StylePopup {
                    id: stylePopup
                    y: colourButton.height + 10
                    x: (colourButton.width - width) / 2
                    tool: colourButton.styleTool
                    title: modeSwitch.pane.toolTitle(colourButton.styleTool)
                }
            }

            // The Pen's line: thickness, dashes and opacity.
            PanelButton {
                id: lineStyleButton
                objectName: "lineStyle"
                panelName: "lineStylePanel"
                readonly property var style: AppSettings.toolStylesJson, AppSettings.toolStyle("ink")
                visible: modeSwitch.pane.tool === "ink"
                iconName: "line-weight"
                tip: qsTr("Line style")
                content: LineStyleControls {
                    lineWidth: lineStyleButton.style.width
                    dash: lineStyleButton.style.dash || "solid"
                    annotationOpacity: lineStyleButton.style.opacity
                    // Arrows only for Lines: a freehand drawing has none.
                    arrows: AppSettings.penStroke === "line" ? (lineStyleButton.style.arrows || "none") : ""
                    onWidthChosen: width => AppSettings.setToolStyle("ink", { width: width })
                    onDashChosen: dash => AppSettings.setToolStyle("ink", { dash: dash })
                    onOpacityChosen: opacity => AppSettings.setToolStyle("ink", { opacity: opacity })
                    onArrowsChosen: arrows => AppSettings.setToolStyle("ink", { arrows: arrows })
                }
            }
        }
    }

    component Segment: Row {
        id: segment

        property string mode
        property string title
        default property alias tools: toolRow.data
        readonly property bool selected: modeSwitch.pane.mode === mode

        height: parent.height
        leftPadding: 3
        rightPadding: 3

        AbstractButton {
            id: modeButton
            height: parent.height
            leftPadding: segment.selected ? 9 : 15
            rightPadding: segment.selected ? 9 : 15
            focusPolicy: Qt.NoFocus
            hoverEnabled: true
            contentItem: Text {
                text: segment.title
                font.pixelSize: Theme.smallFontSize
                font.weight: segment.selected ? Font.DemiBold : Font.Normal
                color: segment.selected || modeButton.hovered ? Theme.text : Theme.secondaryText
                opacity: modeButton.pressed ? 0.6 : 1
                verticalAlignment: Text.AlignVCenter
            }
            background: null
            onClicked: modeSwitch.pane.setMode(segment.mode)
        }

        Rectangle {
            visible: segment.selected && !modeSwitch.tight
            anchors.verticalCenter: parent.verticalCenter
            width: 7
            height: 16
            color: "transparent"
            Rectangle { anchors.centerIn: parent; width: 1; height: 16; color: Theme.separator }
        }

        Row {
            id: toolRow
            visible: segment.selected
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3
            opacity: segment.selected ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 150 } }
        }
    }
}
