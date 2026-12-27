import QtQuick 2.0
import Sailfish.Silica 1.0
import harbour.klangfaenger 1.0

CoverBackground {
    Column {
        anchors.centerIn: parent
        width: parent.width - 2*Theme.paddingLarge
        spacing: Theme.paddingMedium

        Label {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            maximumLineCount: 3
            color: Theme.highlightColor
            text: app.albumTitle || "Klangfänger"
        }

        Label {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            visible: app.trackCount > 0
            font.pixelSize: Theme.fontSizeSmall
            text: app.okCount + " / " + app.trackCount
        }

        Label {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            visible: Backend.busy
            font.pixelSize: Theme.fontSizeExtraSmall
            color: Theme.secondaryColor
            text: Backend.command === "list" || Backend.command === "artist" ? qsTr("Liste wird geladen…") : qsTr("Lädt…")
        }

        Label {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            visible: app.queue.length > 0
            font.pixelSize: Theme.fontSizeExtraSmall
            color: Theme.secondaryColor
            text: app.queue.length === 1 ? qsTr("1 wartet") : qsTr("%1 warten").arg(app.queue.length)
        }
    }

    CoverActionList {
        enabled: Backend.busy && Backend.command !== "status"
        CoverAction {
            iconSource: "image://theme/icon-cover-cancel"
            onTriggered: app.stopQueue() // everything; nothing is lost from the queue
        }
    }
}
