import QtQuick 2.0
import Sailfish.Silica 1.0
import harbour.klangfaenger 1.0

// The releases of an artist (app.artistAlbums), attached to the right of the
// main page. When it comes into view it fetches the albums of
// app.wantedArtistUrl if they are not there yet. Tapping one loads its tracks
// on the main page. While a job runs (or albums wait), tapping one puts it
// into the queue instead, or takes it out again; the page stays open.
Page {
    id: page

    property Item mainPage

    // the main page is busy, or albums wait already: add to the queue
    readonly property bool queueing: Backend.busy || app.queue.length > 0

    function fetchIfNeeded() {
        if (status === PageStatus.Active && app.wantedArtistUrl
                && app.artistUrl !== app.wantedArtistUrl && !Backend.albumsBusy) {
            app.requestAlbums(app.wantedArtistUrl)
        }
    }

    onStatusChanged: fetchIfNeeded()

    readonly property var typeNames: ({
        "ALBUM": qsTr("Album"), "EP": "EP", "SINGLE": qsTr("Single"), "COMPILATION": qsTr("Sammlung")
    })

    SilicaListView {
        anchors.fill: parent
        model: app.artistAlbums

        header: Column {
            width: parent.width

            PageHeader {
                title: app.artistName || qsTr("Alben")
                description: app.artistAlbums.length > 0 ? qsTr("%1 Veröffentlichungen").arg(app.artistAlbums.length) : ""
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2*x
                visible: page.queueing
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryHighlightColor
                text: (Backend.busy ? qsTr("Es wird gerade geladen. ") : "")
                      + qsTr("Antippen stellt ein Album in die Warteschlange, es wird danach vollständig geladen.")
                      + (app.queue.length > 0 ? " " + qsTr("Wartend: %1.").arg(app.queue.length) : "")
            }

            Item { width: 1; height: Theme.paddingMedium; visible: page.queueing }
        }

        delegate: BackgroundItem {
            id: item
            width: ListView.view.width
            height: Theme.itemSizeLarge
            readonly property bool queued: app.queueIndex(modelData.url) >= 0
            readonly property bool running: Backend.busy && Backend.command !== "status"
                                            && settings.lastUrl === modelData.url
            highlighted: down || queued
            enabled: !running

            onClicked: {
                if (queued) {
                    app.dequeue(modelData.url)
                } else if (page.queueing) {
                    app.enqueue(modelData.url, modelData.name,
                                (page.typeNames[modelData.type] || modelData.type || qsTr("Album"))
                                + " · " + app.artistName
                                + (modelData.tracks > 0 ? " · " + qsTr("%1 Titel").arg(modelData.tracks) : ""),
                                modelData.cover)
                } else {
                    page.mainPage.loadLink(modelData.url)
                    pageStack.navigateBack()
                }
            }

            Image {
                id: cover
                x: Theme.horizontalPageMargin
                anchors.verticalCenter: parent.verticalCenter
                width: height
                height: parent.height - 2*Theme.paddingSmall
                sourceSize.height: height
                asynchronous: true
                source: modelData.cover
            }

            Column {
                anchors {
                    left: cover.right
                    leftMargin: Theme.paddingMedium
                    right: parent.right
                    rightMargin: Theme.horizontalPageMargin
                    verticalCenter: parent.verticalCenter
                }

                Label {
                    width: parent.width
                    truncationMode: TruncationMode.Fade
                    textFormat: Text.PlainText
                    color: item.highlighted ? Theme.highlightColor : Theme.primaryColor
                    text: modelData.name
                }
                Label {
                    width: parent.width
                    truncationMode: TruncationMode.Fade
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: item.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
                    text: item.running ? qsTr("wird geladen")
                        : item.queued ? qsTr("in der Warteschlange (%1)").arg(app.queueIndex(modelData.url) + 1)
                        : (modelData.year > 0 ? modelData.year + " · " : "")
                          + (page.typeNames[modelData.type] || modelData.type)
                          + " · " + qsTr("%1 Titel").arg(modelData.tracks)
                }
            }
        }

        BusyIndicator {
            anchors.centerIn: parent
            size: BusyIndicatorSize.Large
            running: Backend.albumsBusy
            visible: running
        }

        ViewPlaceholder {
            enabled: app.artistAlbums.length === 0 && !Backend.albumsBusy
            text: app.albumsError ? qsTr("Die Alben konnten nicht gelesen werden") : qsTr("Keine Alben gefunden")
            hintText: app.albumsError ? qsTr("Zum erneuten Versuch zurück und wieder herwischen.") : ""
        }

        VerticalScrollDecorator { }
    }
}
