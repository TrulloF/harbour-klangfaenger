import QtQuick 2.0
import Sailfish.Silica 1.0
import Sailfish.Pickers 1.0
import harbour.klangfaenger 1.0

Page {
    id: page

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        PullDownMenu {
            MenuItem {
                text: "Über Klangfänger"
                onClicked: pageStack.push(Qt.resolvedUrl("AboutPage.qml"))
            }
        }

        Column {
            id: column
            width: parent.width
            spacing: Theme.paddingMedium

            PageHeader { title: "Einstellungen" }

            SectionHeader { text: "Speichern" }

            ValueButton {
                label: "Ordner"
                value: app.musicDir()
                onClicked: pageStack.push(folderPicker)
            }

            Component {
                id: folderPicker
                FolderPickerDialog {
                    path: app.musicDir()
                    title: "Ordner für die Musik"
                    onAccepted: settings.musicDir = selectedPath
                }
            }

            ComboBox {
                label: "Ordner und Dateinamen"
                currentIndex: settings.layout
                menu: ContextMenu {
                    MenuItem { text: "Album / 01 - Titel" }
                    MenuItem { text: "Interpret / Album / 01 - Titel" }
                    MenuItem { text: "Interpret - Titel" }
                }
                onCurrentIndexChanged: settings.layout = currentIndex
            }

            ComboBox {
                id: formatBox
                readonly property var formats: ["opus", "m4a", "mp3"]
                label: "Format"
                description: [
                    "Opus: so, wie YouTube Music den Ton liefert, ohne Umwandlung. Beste Qualität.",
                    "M4A (AAC): läuft auch auf älteren Geräten; wird umgewandelt.",
                    "MP3: läuft überall, auch auf alten Autoradios und MP3-Spielern; wird umgewandelt."
                ][currentIndex]
                currentIndex: Math.max(0, formats.indexOf(settings.format))
                menu: ContextMenu {
                    MenuItem { text: "Opus" }
                    MenuItem { text: "M4A (AAC)" }
                    MenuItem { text: "MP3" }
                }
                onCurrentIndexChanged: settings.format = formats[currentIndex]
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2*x
                visible: settings.format === "mp3"
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.fontSizeSmall
                color: Backend.mp3Ffmpeg ? Theme.highlightColor : Theme.secondaryHighlightColor
                text: Backend.mp3Ffmpeg
                      ? "MP3-Unterstützung ist geladen."
                      : Backend.mp3Downloading
                        ? "MP3-Unterstützung wird geladen… " + Math.round(100 * Backend.mp3Progress) + " %"
                        : "Für MP3 braucht Klangfänger eine Zusatzkomponente (ffmpeg mit MP3-Encoder). "
                          + "Einmaliger Download von etwa 48 MB."
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2*x
                visible: settings.format === "mp3" && !!Backend.mp3Error
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.errorColor
                text: "Etwas ist schiefgegangen: " + Backend.mp3Error
            }

            ProgressBar {
                width: parent.width
                visible: settings.format === "mp3" && Backend.mp3Downloading
                minimumValue: 0
                maximumValue: 1
                value: Backend.mp3Progress
            }

            Button {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: settings.format === "mp3" && !Backend.mp3Ffmpeg
                text: Backend.mp3Downloading ? "Anhalten" : "MP3-Unterstützung laden"
                onClicked: Backend.mp3Downloading ? Backend.cancelMp3() : Backend.installMp3()
            }

            Button {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: !!Backend.mp3Ffmpeg && settings.format !== "mp3"
                text: "MP3-Unterstützung entfernen"
                onClicked: Backend.removeMp3()
            }

            SectionHeader { text: "YouTube" }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2*x
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.secondaryHighlightColor
                text: "Die Musik kommt von YouTube Music. Dafür braucht es eine Zusatzkomponente (Deno), "
                      + "sonst schlagen Downloads öfter fehl. Ist Filmfänger installiert und hat sie schon "
                      + "geladen, wird dessen Kopie mitbenutzt."
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2*x
                wrapMode: Text.WordWrap
                color: Theme.highlightColor
                text: {
                    switch (Deno.status) {
                    case Deno.StatusReady:
                        return Deno.updateAvailable
                                ? "Zusatzkomponente installiert (Version " + Deno.version + "). Eine neuere Version ist verfügbar."
                                : "Zusatzkomponente installiert (Version " + Deno.version + ")."
                    case Deno.StatusDownloading:
                        return "Zusatzkomponente wird heruntergeladen… " + Math.round(100 * Deno.progress) + " %"
                    case Deno.StatusInstalling:
                        return "Zusatzkomponente wird installiert…"
                    default:
                        return Deno.sharedPath
                                ? "Die Zusatzkomponente von Filmfänger wird mitbenutzt."
                                : "Zusatzkomponente nicht installiert (Download etwa 41 MB, belegt etwa 90 MB)."
                    }
                }
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2*x
                visible: !!Deno.error
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.errorColor
                text: "Etwas ist schiefgegangen: " + Deno.error
            }

            ProgressBar {
                width: parent.width
                visible: Deno.status === Deno.StatusDownloading
                minimumValue: 0
                maximumValue: 1
                value: Deno.progress
            }

            Button {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: Deno.supported && Deno.status !== Deno.StatusInstalling
                         && !(Deno.status === Deno.StatusReady && !Deno.updateAvailable)
                         && !(Deno.status === Deno.StatusUnavailable && Deno.sharedPath)
                text: Deno.status === Deno.StatusDownloading ? "Anhalten"
                    : Deno.status === Deno.StatusReady ? "Zusatzkomponente aktualisieren"
                    : "Zusatzkomponente installieren"
                onClicked: Deno.status === Deno.StatusDownloading ? Deno.cancel() : Deno.download()
            }

            Button {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: Deno.status === Deno.StatusReady
                text: "Zusatzkomponente entfernen"
                onClicked: Deno.remove()
            }

            SectionHeader { text: "spotDL und yt-dlp" }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2*x
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.secondaryHighlightColor
                text: "spotDL sucht die Titel, yt-dlp lädt sie von YouTube Music. Wenn YouTube etwas ändert, "
                      + "hilft meist ein Update. yt-dlp kommt aus den täglichen Builds, dort sind Korrekturen zuerst."
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2*x
                wrapMode: Text.WordWrap
                color: Theme.highlightColor
                text: Backend.setupStatus === Backend.Installing
                      ? (Backend.setupLine || "spotDL und yt-dlp werden aktualisiert…")
                      : Backend.spotdlVersion ? "spotDL " + Backend.spotdlVersion
                                                + (Backend.ytdlpVersion ? " und yt-dlp " + Backend.ytdlpVersion : "")
                                                + " sind eingerichtet."
                      : "spotDL ist nicht eingerichtet."
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2*x
                visible: !!Backend.setupError
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.errorColor
                text: Backend.setupError
            }

            Button {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: Backend.setupStatus === Backend.Ready
                enabled: !Backend.busy
                text: "Beide aktualisieren"
                onClicked: Backend.setup()
            }
        }

        VerticalScrollDecorator { }
    }
}
