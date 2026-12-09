// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls.Basic
import NoteIt

// The saved signatures (kind "signature") or the stamps (kind "stamp": the standard
// ones and the user's), each shown as it looks, then entries to make new ones. A choice
// is reported with `chosen`; the "New…" entries with `create` ("signature", "text" or
// "image").
Menu {
    id: menu

    property string kind: "stamp"
    /// The choice shown ticked.
    property string current: ""

    signal chosen(string choice)
    signal create(string what)

    MenuItem {
        visible: menu.kind === "signature" && StampLibrary.signatures.length === 0
        height: visible ? implicitHeight : 0
        enabled: false
        text: qsTr("No saved signatures")
    }
    Repeater {
        model: menu.kind === "signature" ? StampLibrary.signatures : StampLibrary.standardStamps
        StampMenuItem {
            required property var modelData
            choice: modelData.id
            checkable: true
            checked: menu.current === modelData.id
            removable: menu.kind === "signature"
            onTriggered: menu.chosen(modelData.id)
            onRemoveRequested: {
                menu.close()
                StampLibrary.remove(modelData.id)
            }
        }
    }
    MenuSeparator {
        visible: menu.kind === "stamp" && StampLibrary.stamps.length > 0
        height: visible ? implicitHeight : 0
    }
    Repeater {
        model: menu.kind === "stamp" ? StampLibrary.stamps : []
        StampMenuItem {
            required property var modelData
            choice: modelData.id
            checkable: true
            checked: menu.current === modelData.id
            removable: true
            onTriggered: menu.chosen(modelData.id)
            onRemoveRequested: {
                menu.close()
                StampLibrary.remove(modelData.id)
            }
        }
    }
    MenuSeparator {}
    MenuItem {
        visible: menu.kind === "signature"
        height: visible ? implicitHeight : 0
        text: qsTr("New Signature…")
        onTriggered: menu.create("signature")
    }
    MenuItem {
        visible: menu.kind === "stamp"
        height: visible ? implicitHeight : 0
        text: qsTr("New Text Stamp…")
        onTriggered: menu.create("text")
    }
    MenuItem {
        visible: menu.kind === "stamp"
        height: visible ? implicitHeight : 0
        text: qsTr("Image Stamp…")
        onTriggered: menu.create("image")
    }
}
