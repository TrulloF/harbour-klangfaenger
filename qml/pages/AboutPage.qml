import QtQuick 2.0
import Sailfish.Silica 1.0
import harbour.klangfaenger 1.0

Page {
    SilicaFlickable {
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        Column {
            id: column
            width: parent.width
            spacing: Theme.paddingLarge

            PageHeader { title: "Über Klangfänger" }

            Image {
                anchors.horizontalCenter: parent.horizontalCenter
                source: "/usr/share/icons/hicolor/172x172/apps/harbour-klangfaenger.png"
                width: Theme.iconSizeExtraLarge
                height: width
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2*x
                wrapMode: Text.WordWrap
                color: Theme.highlightColor
                text: "Klangfänger lädt die Titel von Spotify-Links (Titel, Alben, Playlists, Künstler) herunter. "
                      + "Spotify liefert nur die Angaben zu den Titeln, die Musik kommt von YouTube Music. "
                      + "Titel, die spotDL nicht findet, sucht Klangfänger auf YouTube und nimmt nur "
                      + "Ergebnisse mit passender Länge."
            }

            LinkedLabel {
                x: Theme.horizontalPageMargin
                width: parent.width - 2*x
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.secondaryHighlightColor
                linkColor: Theme.secondaryColor
                plainText: "Benutzt spotDL (MIT, https://github.com/spotDL/spotify-downloader), "
                           + "yt-dlp (Unlicense) und Deno (MIT).\n\n"
                           + (Backend.spotdlVersion ? "spotDL " + Backend.spotdlVersion : "")
            }
        }
    }
}
