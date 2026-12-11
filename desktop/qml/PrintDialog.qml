// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects
import NoteIt

// File ▸ Print: the app's own dialog, on every system, as the Apple app's print panel
// has its Annotations options. A preview of the pages as they'll print beside the
// printer, copies, pages, paper and two-sided; then "Print annotations" and "Notes in
// margin". "Save as PDF" in the printer list writes a PDF instead (Main.qml asks where).
// show() opens it for a document; `accepted` hands over the options PdfDocument.print()
// takes (without the file, for a PDF).
Popup {
    id: dialog

    property PdfDocument document
    /// "" for Save as PDF.
    property string printer: ""
    property var printers: []
    property var details: ({ papers: [], paper: "", duplex: false })
    property string paper: ""
    property int copies: 1
    property bool twoSided: false
    /// The page shown in the preview: an index into `pages`.
    property int previewIndex: 0

    readonly property bool toPdf: printer === ""
    readonly property int pageCount: document ? document.pageCount : 0
    /// The pages the box names (all when it's empty), 0-based; empty when it doesn't make sense.
    readonly property var pages: {
        if (rangeField.text.trim() === "") {
            const all = []
            for (let p = 0; p < pageCount; ++p)
                all.push(p)
            return all
        }
        return document ? document.parsePageRange(rangeField.text, pageCount) : []
    }
    readonly property bool valid: pages.length > 0
    readonly property string previewMode: !AppSettings.printAnnotations ? "plain"
        : AppSettings.printNotesInMargin ? "margin" : "annotated"

    /// The options for PdfDocument.print(), and whether they're for a PDF.
    signal accepted(var options, bool toPdf)

    function show(doc) {
        document = doc
        rangeField.text = ""
        previewIndex = 0
        copies = 1
        printers = Printers.names()
        // The printer used last, else the system's default, else Save as PDF.
        const last = AppSettings.printer
        choosePrinter(last === "pdf" ? ""
            : printers.indexOf(last) >= 0 ? last
            : Printers.defaultName() !== "" ? Printers.defaultName()
            : printers.length > 0 ? printers[0] : "")
        open()
    }
    function choosePrinter(name) {
        printer = name
        details = name !== "" ? Printers.details(name) : { papers: [], paper: "", duplex: false }
        if (details.papers.indexOf(paper) < 0)
            paper = details.paper
        if (!details.duplex)
            twoSided = false
    }
    function accept() {
        if (!valid)
            return
        AppSettings.printer = toPdf ? "pdf" : printer
        const all = pages.length === pageCount && rangeField.text.trim() === ""
        const options = {
            printer: printer,
            copies: copies,
            duplex: twoSided,
            paper: paper,
            pages: all ? [] : pages,
            annotations: AppSettings.printAnnotations,
            notesInMargin: AppSettings.printNotesInMargin
        }
        const pdf = toPdf
        close()
        accepted(options, pdf)
    }

    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(760, (parent ? parent.width : 760) - 40)
    height: Math.min(520, (parent ? parent.height : 520) - 40)
    modal: true
    focus: true
    padding: 0
    closePolicy: Popup.CloseOnEscape
    onPagesChanged: previewIndex = Math.min(previewIndex, Math.max(0, pages.length - 1))

    Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, Theme.dark ? 0.45 : 0.22) }

    // An island, but opaque: the page behind would show through the preview.
    background: Item {
        RectangularShadow {
            anchors.fill: parent
            radius: 14
            offset.y: 5
            blur: 24
            color: Theme.islandShadow
        }
        Rectangle {
            anchors.fill: parent
            radius: 14
            color: Theme.island
            border.color: Theme.islandEdge
            border.width: 0.5
        }
    }

    // A label above its control.
    component Field: Column {
        property alias label: caption.text
        width: parent ? parent.width : 0
        spacing: 5
        Text {
            id: caption
            font.pixelSize: Theme.smallFontSize
            color: Theme.secondaryText
        }
    }

    // A pop-up list: the current choice, a chevron; a click opens the choices.
    component Choice: AbstractButton {
        id: choice
        /// [{ id, title }]
        property var options: []
        property string current
        signal chosen(string id)
        readonly property var currentOption: options.find(o => o.id === current)

        width: parent ? parent.width : 0
        implicitHeight: 28
        hoverEnabled: true
        focusPolicy: Qt.NoFocus
        leftPadding: 9
        rightPadding: 9
        onClicked: menu.popup(choice, 0, choice.height + 2)

        contentItem: Item {
            Text {
                anchors.left: parent.left
                anchors.right: chevron.left
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                text: choice.currentOption ? choice.currentOption.title : ""
                elide: Text.ElideRight
                font.pixelSize: Theme.smallFontSize
                color: Theme.text
            }
            Icon {
                id: chevron
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                name: "chevron-down"
                size: 11
                color: Theme.secondaryText
            }
        }
        background: Rectangle {
            radius: 6
            color: choice.pressed ? Theme.pressed : choice.hovered ? Qt.tint(Theme.field, Theme.hover) : Theme.field
            border.width: 0.5
            border.color: Theme.islandEdge
        }

        Menu {
            id: menu
            width: Math.max(implicitWidth, choice.width)
            Instantiator {
                model: choice.options
                delegate: MenuItem {
                    required property var modelData
                    text: modelData.title
                    checked: modelData.id === choice.current
                    onTriggered: choice.chosen(modelData.id)
                }
                onObjectAdded: (index, object) => menu.insertItem(index, object)
                onObjectRemoved: (index, object) => menu.removeItem(object)
            }
        }
    }

    contentItem: Item {
        focus: true
        Keys.onReturnPressed: dialog.accept()
        Keys.onEnterPressed: dialog.accept()

        // ---- The preview ----
        Rectangle {
            id: previewArea
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.right: controls.left
            anchors.margins: 8
            anchors.rightMargin: 0
            radius: 9
            color: Theme.canvas

            Image {
                id: preview
                objectName: "printPreview"
                readonly property int page: dialog.valid ? dialog.pages[dialog.previewIndex] : -1
                anchors.fill: parent
                anchors.margins: 24
                anchors.bottomMargin: 48
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                smooth: true
                mipmap: true
                sourceSize.width: Math.round(width * Screen.devicePixelRatio)
                source: dialog.opened && dialog.document && page >= 0
                    ? "image://pages/" + dialog.document.docId + "/" + page + "?print=" + dialog.previewMode
                      + "&r=" + dialog.document.revision
                    : ""

                // The sheet's edge and shadow, around the image as drawn.
                Rectangle {
                    z: -1
                    x: (parent.width - parent.paintedWidth) / 2 - 0.5
                    y: (parent.height - parent.paintedHeight) / 2 - 0.5
                    width: parent.paintedWidth + 1
                    height: parent.paintedHeight + 1
                    visible: parent.status === Image.Ready
                    color: "white"
                    border.width: 0.5
                    border.color: Theme.paperEdge
                }
            }
            BusyIndicator {
                anchors.centerIn: preview
                width: 28
                height: 28
                running: preview.status === Image.Loading
            }
            Text {
                anchors.centerIn: preview
                visible: !dialog.valid
                text: qsTr("No pages")
                font.pixelSize: Theme.smallFontSize
                color: Theme.secondaryText
            }

            // ‹ Page 3 (2 of 5) ›
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 12
                spacing: 6
                visible: dialog.valid
                Repeater {
                    model: [-1, 0, 1]
                    delegate: Item {
                        id: navItem
                        required property int modelData
                        width: modelData === 0 ? pageLabel.implicitWidth + 8 : 24
                        height: 24
                        Text {
                            id: pageLabel
                            anchors.centerIn: parent
                            visible: navItem.modelData === 0
                            text: dialog.pages.length === dialog.pageCount
                                ? qsTr("Page %1 of %2").arg(preview.page + 1).arg(dialog.pageCount)
                                : qsTr("Page %1 (%2 of %3)").arg(preview.page + 1).arg(dialog.previewIndex + 1)
                                      .arg(dialog.pages.length)
                            font.pixelSize: Theme.smallFontSize
                            color: Theme.secondaryText
                        }
                        AbstractButton {
                            id: navButton
                            anchors.fill: parent
                            visible: navItem.modelData !== 0
                            objectName: navItem.modelData < 0 ? "printPreviousPage" : navItem.modelData > 0 ? "printNextPage" : ""
                            enabled: navItem.modelData < 0 ? dialog.previewIndex > 0
                                                           : dialog.previewIndex < dialog.pages.length - 1
                            hoverEnabled: true
                            focusPolicy: Qt.NoFocus
                            onClicked: dialog.previewIndex += navItem.modelData
                            contentItem: Icon {
                                name: navItem.modelData < 0 ? "chevron-left" : "chevron-right"
                                size: 14
                                color: navButton.enabled ? Theme.text : Theme.tertiaryText
                            }
                            background: Rectangle {
                                radius: 6
                                color: navButton.pressed ? Theme.pressed : navButton.hovered ? Theme.hover : "transparent"
                            }
                        }
                    }
                }
            }
        }

        // ---- The choices ----
        Item {
            id: controls
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 290

            Flickable {
                anchors.fill: parent
                anchors.margins: 22
                anchors.bottomMargin: buttons.height + 22 + 14
                contentHeight: column.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: column
                    width: parent.width
                    spacing: 14

                    Text {
                        width: parent.width
                        text: dialog.document ? qsTr("Print “%1”").arg(dialog.document.title) : ""
                        elide: Text.ElideMiddle
                        font.pixelSize: Theme.fontSize
                        font.weight: Font.DemiBold
                        color: Theme.text
                    }

                    Field {
                        label: qsTr("Printer")
                        Choice {
                            objectName: "printPrinter"
                            options: [{ id: "", title: qsTr("Save as PDF") }]
                                .concat(dialog.printers.map(name => ({ id: name, title: name })))
                            current: dialog.printer
                            onChosen: id => dialog.choosePrinter(id)
                        }
                    }

                    Field {
                        label: qsTr("Pages")
                        TextField {
                            id: rangeField
                            objectName: "printPages"
                            width: parent.width
                            font.pixelSize: Theme.smallFontSize
                            color: Theme.text
                            placeholderText: qsTr("All, or e.g. 1–3, 7")
                            placeholderTextColor: Theme.secondaryText
                            selectByMouse: true
                            leftPadding: 8
                            rightPadding: 8
                            background: Rectangle {
                                implicitHeight: 28
                                radius: 6
                                color: Theme.field
                                border.width: rangeField.activeFocus ? 2 : 0.5
                                border.color: rangeField.activeFocus ? Theme.accent : Theme.islandEdge
                            }
                            Keys.onReturnPressed: dialog.accept()
                            Keys.onEnterPressed: dialog.accept()
                        }
                        Text {
                            width: parent.width
                            visible: !dialog.valid
                            text: qsTr("Use page numbers from 1 to %1, like 1–3, 7.").arg(dialog.pageCount)
                            wrapMode: Text.Wrap
                            font.pixelSize: Theme.captionFontSize
                            color: Theme.warning
                        }
                    }

                    Row {
                        visible: !dialog.toPdf
                        width: parent.width
                        spacing: 10
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - stepper.width - parent.spacing
                            text: qsTr("Copies")
                            font.pixelSize: Theme.smallFontSize
                            color: Theme.text
                        }
                        Row {
                            id: stepper
                            spacing: 2
                            Repeater {
                                model: ["minus", "", "plus"]
                                delegate: Item {
                                    id: stepItem
                                    required property string modelData
                                    width: modelData === "" ? 34 : 26
                                    height: 26
                                    Text {
                                        anchors.centerIn: parent
                                        visible: stepItem.modelData === ""
                                        objectName: "printCopies"
                                        text: dialog.copies
                                        font.pixelSize: Theme.smallFontSize
                                        font.features: { "tnum": 1 }
                                        color: Theme.text
                                    }
                                    AbstractButton {
                                        id: stepButton
                                        anchors.fill: parent
                                        visible: stepItem.modelData !== ""
                                        enabled: stepItem.modelData === "minus" ? dialog.copies > 1 : dialog.copies < 999
                                        hoverEnabled: true
                                        focusPolicy: Qt.NoFocus
                                        autoRepeat: true
                                        onClicked: dialog.copies += stepItem.modelData === "minus" ? -1 : 1
                                        contentItem: Icon {
                                            name: stepItem.modelData
                                            size: 13
                                            color: stepButton.enabled ? Theme.text : Theme.tertiaryText
                                        }
                                        background: Rectangle {
                                            radius: 6
                                            color: stepButton.pressed ? Theme.pressed : stepButton.hovered ? Theme.hover : Theme.field
                                            border.width: 0.5
                                            border.color: Theme.islandEdge
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Field {
                        label: qsTr("Paper")
                        visible: !dialog.toPdf && dialog.details.papers.length > 0
                        Choice {
                            objectName: "printPaper"
                            options: dialog.details.papers.map(name => ({ id: name, title: name }))
                            current: dialog.paper
                            onChosen: id => dialog.paper = id
                        }
                    }

                    ToggleSwitch {
                        objectName: "printTwoSided"
                        width: parent.width
                        visible: !dialog.toPdf && dialog.details.duplex
                        text: qsTr("Two-sided")
                        checked: dialog.twoSided
                        onToggled: dialog.twoSided = checked
                    }

                    Rectangle {
                        width: parent.width
                        height: 1
                        color: Theme.separator
                    }

                    ToggleSwitch {
                        objectName: "printAnnotations"
                        width: parent.width
                        text: qsTr("Print annotations")
                        checked: AppSettings.printAnnotations
                        onToggled: AppSettings.printAnnotations = checked
                    }
                    Column {
                        width: parent.width
                        spacing: 3
                        ToggleSwitch {
                            objectName: "printNotesInMargin"
                            width: parent.width
                            enabled: AppSettings.printAnnotations
                            opacity: enabled ? 1 : 0.5
                            text: qsTr("Notes in margin")
                            checked: AppSettings.printNotesInMargin
                            onToggled: AppSettings.printNotesInMargin = checked
                        }
                        Text {
                            width: parent.width - 44
                            opacity: AppSettings.printAnnotations ? 1 : 0.5
                            text: qsTr("Each page on a wider page, with its annotations and edits written out beside it.")
                            wrapMode: Text.Wrap
                            font.pixelSize: Theme.captionFontSize
                            color: Theme.secondaryText
                        }
                    }
                }
            }

            Row {
                id: buttons
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 22
                spacing: 8
                DialogButton {
                    objectName: "cancelPrint"
                    text: qsTr("Cancel")
                    onClicked: dialog.close()
                }
                DialogButton {
                    objectName: "acceptPrint"
                    isDefault: true
                    text: dialog.toPdf ? qsTr("Save…") : qsTr("Print")
                    enabled: dialog.valid
                    onClicked: dialog.accept()
                }
            }
        }
    }
}
