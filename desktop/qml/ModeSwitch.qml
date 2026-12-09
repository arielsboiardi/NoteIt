// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls.Basic
import NoteIt

// "View" and "Annotate". The selected mode shows its tools next to its name; a pill
// slides between the two.
Item {
    id: modeSwitch

    required property Item pane // a DocumentPane, which contains this: Qt 6.10 refuses the cycle
    property bool tight: false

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
                    // Area tool, of an outline or a filled area; Underline, of a straight or
                    // squiggly line; Proofreading, of striking out, replacing or inserting text.
                    sourceComponent: modelData.id === "ink" ? penButton
                                   : modelData.id === "area" ? areaButton
                                   : modelData.id === "signature" || modelData.id === "stamp" ? stampButton
                                   : modelData.id === "underline" ? underlineButton
                                   : modelData.id === "strikeOut" ? textEditButton : toolButton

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
                        // The Area tool, showing whether it draws an outline, a fill or both
                        // (set in the format bar).
                        ChromeButton {
                            id: areaTool
                            objectName: "areaButton"
                            readonly property var style: AppSettings.toolStylesJson, AppSettings.toolStyle("area")
                            readonly property bool fills: !!style.fill
                            readonly property bool outlines: style.outline !== false || !fills
                            iconName: !fills ? toolLoader.modelData.icon
                                    : outlines ? "square-dashed-filled" : "square-filled"
                            active: modeSwitch.pane.tool === "area"
                            tip: Shortcuts.tip(fills ? qsTr("Area: drag to mark and fill an area")
                                                     : qsTr("Area: drag to outline an area"),
                                               Shortcuts.tool(toolLoader.index + 1))
                            onClicked: modeSwitch.pane.selectTool("area")
                        }
                    }
                    Component {
                        id: stampButton
                        // The Signature and Stamp tools: the ▾ picks what they place, or
                        // makes a new one.
                        SplitButton {
                            id: stampTool
                            readonly property string kind: toolLoader.modelData.id
                            objectName: kind + "Button"
                            iconName: toolLoader.modelData.icon
                            active: modeSwitch.pane.tool === kind
                            tip: Shortcuts.tip(kind === "signature" ? qsTr("Signature: click or drag to sign")
                                                                    : qsTr("Stamp: click or drag to stamp"),
                                               Shortcuts.tool(toolLoader.index + 1))
                            externalMenu: stampMenu
                            onClicked: modeSwitch.pane.selectTool(kind)

                            StampMenu {
                                id: stampMenu
                                kind: stampTool.kind
                                current: stampTool.kind === "signature" ? modeSwitch.pane.view.signatureChoice
                                                                        : AppSettings.activeStamp
                                onChosen: choice => {
                                    if (stampTool.kind === "signature")
                                        AppSettings.activeSignature = choice
                                    else
                                        AppSettings.activeStamp = choice
                                    if (modeSwitch.pane.tool !== stampTool.kind)
                                        modeSwitch.pane.selectTool(stampTool.kind)
                                }
                                onCreate: what => {
                                    if (modeSwitch.pane.tool !== stampTool.kind)
                                        modeSwitch.pane.selectTool(stampTool.kind)
                                    modeSwitch.pane.view.createStamp(what)
                                }
                            }
                        }
                    }
                    Component {
                        id: underlineButton
                        SplitButton {
                            objectName: "underlineButton"
                            readonly property var current: AppSettings.underlineStyles.find(
                                s => s.id === AppSettings.underlineStyle) || AppSettings.underlineStyles[0]
                            iconName: current.icon
                            active: modeSwitch.pane.tool === "underline"
                            tip: Shortcuts.tip(current.title, Shortcuts.tool(toolLoader.index + 1))
                            onClicked: modeSwitch.pane.selectTool("underline")

                            Repeater {
                                model: AppSettings.underlineStyles
                                MenuItem {
                                    required property var modelData
                                    text: modelData.title
                                    checkable: true
                                    checked: AppSettings.underlineStyle === modelData.id
                                    onTriggered: {
                                        AppSettings.underlineStyle = modelData.id
                                        if (modeSwitch.pane.tool !== "underline")
                                            modeSwitch.pane.selectTool("underline")
                                    }
                                }
                            }
                        }
                    }
                    Component {
                        id: textEditButton
                        SplitButton {
                            objectName: "textEditButton"
                            readonly property var current: AppSettings.textEdits.find(
                                e => e.id === AppSettings.textEdit) || AppSettings.textEdits[0]
                            iconName: current.icon
                            active: modeSwitch.pane.tool === "strikeOut"
                            tip: Shortcuts.tip(current.title + ": " + current.help, Shortcuts.tool(toolLoader.index + 1))
                            onClicked: modeSwitch.pane.selectTool("strikeOut")

                            Repeater {
                                model: AppSettings.textEdits
                                MenuItem {
                                    required property var modelData
                                    text: modelData.title
                                    checkable: true
                                    checked: AppSettings.textEdit === modelData.id
                                    onTriggered: {
                                        AppSettings.textEdit = modelData.id
                                        if (modeSwitch.pane.tool !== "strikeOut")
                                            modeSwitch.pane.selectTool("strikeOut")
                                    }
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
                // Stamps and signatures have their own colours.
                visible: modeSwitch.pane.tool !== "signature" && modeSwitch.pane.tool !== "stamp"
                // Insert Text has its own style; with no tool, the highlighter's.
                readonly property string styleTool: modeSwitch.pane.tool === "strikeOut" && AppSettings.textEdit === "insert"
                    ? "insertText"
                    : modeSwitch.pane.isAnnotateTool(modeSwitch.pane.tool) ? modeSwitch.pane.tool : "highlight"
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
                                   || colourButton.styleTool === "text"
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
