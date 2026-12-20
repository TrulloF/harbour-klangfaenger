import QtQuick 2.0
import Sailfish.Silica 1.0
import harbour.klangfaenger 1.0

// The releases of an artist (app.artistAlbums). Tapping one loads its tracks
// on the main page.
Page {
    id: page

    property Item mainPage

    readonly property var typeNames: ({
        "ALBUM": "Album", "EP": "EP", "SINGLE": "Single", "COMPILATION": "Sammlung"
    })

    SilicaListView {
        anchors.fill: parent
        model: app.artistAlbums

        header: PageHeader {
            title: app.artistName
            description: app.artistAlbums.length + " Veröffentlichungen"
        }

        delegate: BackgroundItem {
            id: item
            width: ListView.view.width
            height: Theme.itemSizeLarge
            enabled: !Backend.busy

            onClicked: {
                page.mainPage.loadLink(modelData.url)
                pageStack.pop(page.mainPage)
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
                    text: (modelData.year > 0 ? modelData.year + " · " : "")
                          + (page.typeNames[modelData.type] || modelData.type)
                          + " · " + modelData.tracks + " Titel"
                }
            }
        }

        ViewPlaceholder {
            enabled: app.artistAlbums.length === 0
            text: "Keine Alben gefunden"
        }

        VerticalScrollDecorator { }
    }
}
