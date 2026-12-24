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
                text: qsTr("Über Klangfänger")
                onClicked: pageStack.push(Qt.resolvedUrl("AboutPage.qml"))
            }
        }

        Column {
            id: column
            width: parent.width
            spacing: Theme.paddingMedium

            PageHeader { title: qsTr("Einstellungen") }

            SectionHeader { text: qsTr("Speichern") }

            ValueButton {
                label: qsTr("Ordner")
                value: app.musicDir()
                onClicked: pageStack.push(folderPicker)
            }

            Component {
                id: folderPicker
                FolderPickerDialog {
                    path: app.musicDir()
                    title: qsTr("Ordner für die Musik")
                    onAccepted: settings.musicDir = selectedPath
                }
            }

            ComboBox {
                label: qsTr("Ordner und Dateinamen")
                currentIndex: settings.layout
                menu: ContextMenu {
                    MenuItem { text: qsTr("Album / 01 - Titel") }
                    MenuItem { text: qsTr("Interpret / Album / 01 - Titel") }
                    MenuItem { text: qsTr("Interpret - Titel") }
                }
                onCurrentIndexChanged: settings.layout = currentIndex
            }

            ComboBox {
                id: formatBox
                readonly property var formats: ["opus", "m4a", "mp3"]
                label: qsTr("Format")
                description: [
                    qsTr("Opus: so, wie YouTube Music den Ton liefert, ohne Umwandlung. Beste Qualität."),
                    qsTr("M4A (AAC): läuft auch auf älteren Geräten; wird umgewandelt."),
                    qsTr("MP3: läuft überall, auch auf alten Autoradios und MP3-Spielern; wird umgewandelt.")
                ][currentIndex]
                currentIndex: Math.max(0, formats.indexOf(settings.format))
                menu: ContextMenu {
                    MenuItem { text: qsTr("Opus") }
                    MenuItem { text: qsTr("M4A (AAC)") }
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
                      ? qsTr("MP3-Unterstützung ist geladen.")
                      : Backend.mp3Downloading
                        ? qsTr("MP3-Unterstützung wird geladen… %1 %").arg(Math.round(100 * Backend.mp3Progress))
                        : qsTr("Für MP3 braucht Klangfänger eine Zusatzkomponente (ffmpeg mit MP3-Encoder). Einmaliger Download von etwa 48 MB.")
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2*x
                visible: settings.format === "mp3" && !!Backend.mp3Error
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.errorColor
                text: qsTr("Etwas ist schiefgegangen: %1").arg(Backend.mp3Error)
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
                text: Backend.mp3Downloading ? qsTr("Anhalten") : qsTr("MP3-Unterstützung laden")
                onClicked: Backend.mp3Downloading ? Backend.cancelMp3() : Backend.installMp3()
            }

            Button {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: !!Backend.mp3Ffmpeg && settings.format !== "mp3"
                text: qsTr("MP3-Unterstützung entfernen")
                onClicked: Backend.removeMp3()
            }

            SectionHeader { text: "YouTube" }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2*x
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.secondaryHighlightColor
                text: qsTr("Die Musik kommt von YouTube Music. Dafür braucht es eine Zusatzkomponente (Deno), sonst schlagen Downloads öfter fehl. Ist Filmfänger installiert und hat sie schon geladen, wird dessen Kopie mitbenutzt.")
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
                                ? qsTr("Zusatzkomponente installiert (Version %1). Eine neuere Version ist verfügbar.").arg(Deno.version)
                                : qsTr("Zusatzkomponente installiert (Version %1).").arg(Deno.version)
                    case Deno.StatusDownloading:
                        return qsTr("Zusatzkomponente wird heruntergeladen… %1 %").arg(Math.round(100 * Deno.progress))
                    case Deno.StatusInstalling:
                        return qsTr("Zusatzkomponente wird installiert…")
                    default:
                        return Deno.sharedPath
                                ? qsTr("Die Zusatzkomponente von Filmfänger wird mitbenutzt.")
                                : qsTr("Zusatzkomponente nicht installiert (Download etwa 41 MB, belegt etwa 90 MB).")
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
                text: qsTr("Etwas ist schiefgegangen: %1").arg(Deno.error)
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
                text: Deno.status === Deno.StatusDownloading ? qsTr("Anhalten")
                    : Deno.status === Deno.StatusReady ? qsTr("Zusatzkomponente aktualisieren")
                    : qsTr("Zusatzkomponente installieren")
                onClicked: Deno.status === Deno.StatusDownloading ? Deno.cancel() : Deno.download()
            }

            Button {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: Deno.status === Deno.StatusReady
                text: qsTr("Zusatzkomponente entfernen")
                onClicked: Deno.remove()
            }

            SectionHeader { text: qsTr("spotDL und yt-dlp") }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2*x
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.secondaryHighlightColor
                text: qsTr("spotDL sucht die Titel, yt-dlp lädt sie von YouTube Music. Wenn YouTube etwas ändert, hilft meist ein Update. yt-dlp kommt aus den täglichen Builds, dort sind Korrekturen zuerst.")
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2*x
                wrapMode: Text.WordWrap
                color: Theme.highlightColor
                text: Backend.setupStatus === Backend.Installing
                      ? (Backend.setupLine || qsTr("spotDL und yt-dlp werden aktualisiert…"))
                      : Backend.spotdlVersion ? (Backend.ytdlpVersion ? qsTr("spotDL %1 und yt-dlp %2 sind eingerichtet.").arg(Backend.spotdlVersion).arg(Backend.ytdlpVersion)
                                                                    : qsTr("spotDL %1 ist eingerichtet.").arg(Backend.spotdlVersion))
                      : qsTr("spotDL ist nicht eingerichtet.")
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
                text: qsTr("Beide aktualisieren")
                onClicked: Backend.setup()
            }
        }

        VerticalScrollDecorator { }
    }
}
