import QtQuick 2.0
import Sailfish.Silica 1.0
import harbour.klangfaenger 1.0

// The same layout in all of our apps (github/CLAUDE.md, "About pages"): icon,
// name and version, what the app does, notes, then license and components.
Page {
    id: page

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        Column {
            id: column
            width: parent.width
            spacing: Theme.paddingLarge

            PageHeader { title: qsTr("Über Klangfänger") }

            Image {
                anchors.horizontalCenter: parent.horizontalCenter
                source: "/usr/share/icons/hicolor/172x172/apps/harbour-klangfaenger.png"
                width: Theme.iconSizeExtraLarge
                height: width
            }

            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Klangfänger" + " " + appVersion
                font.pixelSize: Theme.fontSizeLarge
                color: Theme.highlightColor
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                color: Theme.highlightColor
                text: qsTr("Klangfänger lädt die Titel von Spotify-Links (Titel, Alben, Playlists, Künstler) herunter. Spotify liefert nur die Angaben zu den Titeln, die Musik kommt von YouTube Music. Titel, die spotDL nicht findet, sucht Klangfänger auf YouTube und nimmt nur Ergebnisse mit passender Länge.")
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.secondaryColor
                text: qsTr("Lizenz: MIT\nBenutzt %1 (MIT), %2 (Unlicense), %3 (MIT) und FFmpeg (LGPL/GPL).")
                      .arg("spotDL" + (Backend.spotdlVersion ? " " + Backend.spotdlVersion : ""))
                      .arg("yt-dlp" + (Backend.ytdlpVersion ? " " + Backend.ytdlpVersion : ""))
                      .arg("Deno" + (Deno.version ? " " + Deno.version : ""))
            }
        }

        VerticalScrollDecorator {}
    }
}
