import QtQuick 2.0
import Sailfish.Silica 1.0
import harbour.klangfaenger 1.0

Page {
    id: page

    property string errorText: ""
    property string logLine: ""
    readonly property bool ready: Backend.setupStatus === Backend.Ready

    ListModel { id: tracks }

    function indexOf(url) {
        for (var i = 0; i < tracks.count; ++i) {
            if (tracks.get(i).url === url) {
                return i
            }
        }
        return -1
    }

    property int selectedCount: 0

    function updateCounts() {
        var ok = 0
        var selected = 0
        for (var i = 0; i < tracks.count; ++i) {
            if (tracks.get(i).state === "ok") {
                ++ok
            } else if (tracks.get(i).selected) {
                ++selected
            }
        }
        selectedCount = selected
        app.okCount = ok
        app.trackCount = tracks.count
    }

    function formatDuration(seconds) {
        var s = Math.round(seconds)
        var m = Math.floor(s / 60)
        s = s % 60
        return m + ":" + (s < 10 ? "0" : "") + s
    }

    // the Spotify link in a text (clipboard, text field), or ""
    function spotifyLink(text) {
        var uri = /^\s*spotify:(track|album|playlist|artist):([A-Za-z0-9]+)\s*$/.exec(text)
        if (uri) {
            return "https://open.spotify.com/" + uri[1] + "/" + uri[2]
        }
        var m = /(?:^|\s)(https?:\/\/)?((?:[a-z0-9-]+\.)*spotify\.(?:com|link)\/[^\s"'<>]+)/i.exec(text)
        return m ? "https://" + m[2] : ""
    }

    function loadLink(text) {
        if (!text.trim()) {
            return
        }
        var url = spotifyLink(text)
        if (!url) {
            errorText = "Das ist kein Spotify-Link."
            return
        }
        errorText = ""
        if (/\/artist\/[A-Za-z0-9]+/.test(url)) {
            // the track list stays until an album is chosen
            Backend.listAlbums(url)
            return
        }
        settings.lastUrl = url
        tracks.clear()
        app.albumTitle = ""
        updateCounts()
        Backend.listTracks(url)
    }

    // The album list of an artist has arrived. It opens as soon as this page
    // is in front and not moving.
    property bool albumsPending: false

    function showAlbums() {
        if (albumsPending && status === PageStatus.Active && !pageStack.busy) {
            albumsPending = false
            pageStack.push(Qt.resolvedUrl("AlbumsPage.qml"), { "mainPage": page })
        }
    }

    onStatusChanged: showAlbums()

    Connections {
        target: pageStack
        onBusyChanged: page.showAlbums()
    }

    // a Spotify link shared from the browser or another app (ShareReceiver):
    // it is loaded once spotDL is set up and nothing else runs
    function loadSharedLink() {
        if (ready && !Backend.busy && shareReceiver.hasPending) {
            loadLink(shareReceiver.takePending())
        }
    }

    onReadyChanged: loadSharedLink()

    Connections {
        target: shareReceiver
        onPendingChanged: {
            if (shareReceiver.hasPending) {
                app.activate()
                if (Backend.busy) {
                    page.errorText = "Der geteilte Link wird geladen, sobald der laufende Vorgang fertig ist."
                }
            }
            page.loadSharedLink()
        }
    }

    Connections {
        target: Backend
        onBusyChanged: page.loadSharedLink()
    }

    // A track counts as present only inside the music folder (as in the
    // backend's status), so one that was moved elsewhere can be loaded again.
    Connections {
        target: fileActions
        onDone: {
            if (op === "copy") {
                return
            }
            var present = !!target && target.indexOf(app.musicDir() + "/") === 0
            for (var i = 0; i < tracks.count; ++i) {
                if (tracks.get(i).file === path) {
                    tracks.setProperty(i, "file", present ? target : "")
                    tracks.setProperty(i, "state", present ? "ok" : "missing")
                }
            }
            page.updateCounts()
        }
    }

    function checkFormat() {
        if (!app.formatReady) {
            errorText = "Für MP3 muss erst die MP3-Unterstützung in den Einstellungen geladen werden."
            return false
        }
        return true
    }

    // forgets the list and the link; downloaded files stay
    function clearList() {
        Backend.clearHistory()
        tracks.clear()
        settings.lastUrl = ""
        app.albumTitle = ""
        app.artistName = ""
        app.artistAlbums = []
        errorText = ""
        updateCounts()
    }

    function downloadAll() {
        errorText = ""
        if (!checkFormat()) return
        Backend.download(app.downloadOptions(), [])
    }

    // tracks that are already there are left out
    function selectAll(on) {
        for (var i = 0; i < tracks.count; ++i) {
            tracks.setProperty(i, "selected", on && tracks.get(i).state !== "ok")
        }
        updateCounts()
    }

    function selectedUrls() {
        var urls = []
        for (var i = 0; i < tracks.count; ++i) {
            if (tracks.get(i).selected && tracks.get(i).state !== "ok") {
                urls.push(tracks.get(i).url)
            }
        }
        return urls
    }

    // a track stays selected until it is there, so a cancelled or failed
    // download can be started again
    function downloadSelected() {
        errorText = ""
        var urls = selectedUrls()
        // an empty list would mean all tracks
        if (urls.length === 0 || !checkFormat()) return
        Backend.download(app.downloadOptions(), urls)
    }

    function retry(url) {
        errorText = ""
        if (!checkFormat()) return
        Backend.download(app.downloadOptions(), [url])
    }

    Connections {
        target: Backend
        onEvent: {
            switch (event.event) {
            case "tracks":
                var wasSelected = selectedUrls()
                tracks.clear()
                var albums = {}
                for (var i = 0; i < event.tracks.length; ++i) {
                    var t = event.tracks[i]
                    albums[t.album] = true
                    tracks.append({
                        "url": t.url, "name": t.name, "artists": t.artists.join(", "),
                        "album": t.album, "number": t.number, "duration": t.duration,
                        "state": "", "stage": "", "file": "",
                        "selected": wasSelected.indexOf(t.url) >= 0
                    })
                }
                var names = Object.keys(albums)
                app.albumTitle = names.length === 1 ? names[0]
                               : event.tracks.length + " Titel aus " + names.length + " Alben"
                updateCounts()
                break
            case "albums":
                app.artistName = event.artist
                app.artistAlbums = event.albums
                albumsPending = true
                showAlbums()
                break
            case "state":
                var index = indexOf(event.url)
                if (index >= 0) {
                    // "fehlt" is for tracks that could not be downloaded, not
                    // for those nobody has asked for yet
                    tracks.setProperty(index, "state",
                                       event.state === "missing" && Backend.command === "status" ? "" : event.state)
                    tracks.setProperty(index, "stage", event.state === "busy" ? "Wartet" : "")
                    if (event.file) {
                        tracks.setProperty(index, "file", event.file)
                    }
                    updateCounts()
                }
                break
            case "stage":
                index = indexOf(event.url)
                if (index >= 0) {
                    tracks.setProperty(index, "stage", event.stage)
                }
                break
            case "log":
                logLine = event.line
                break
            case "error":
                errorText = event.message
                break
            }
        }
        onJobFinished: {
            logLine = ""
            if (!ok && command !== "status" && !errorText) {
                errorText = "Abgebrochen oder fehlgeschlagen."
            }
            if (ok && command === "list") {
                // which of the tracks are already there
                Backend.status(app.musicDir(), settings.format)
            }
        }
        onSetupChanged: {
            if (Backend.setupStatus === Backend.Ready && tracks.count === 0) {
                Backend.status(app.musicDir(), settings.format)
            }
        }
    }

    Connections {
        target: settings
        // which tracks are present depends on the format
        onFormatChanged: if (page.ready && !Backend.busy) Backend.status(app.musicDir(), settings.format)
        onMusicDirChanged: if (page.ready && !Backend.busy) Backend.status(app.musicDir(), settings.format)
    }

    Component.onCompleted: {
        if (ready) {
            Backend.status(app.musicDir(), settings.format)
        }
        // a link shared while the app was closed (it waits while status runs)
        loadSharedLink()
    }

    SilicaListView {
        id: list
        anchors.fill: parent
        model: page.ready ? tracks : null

        PullDownMenu {
            MenuItem {
                text: "Über Klangfänger"
                onClicked: pageStack.push(Qt.resolvedUrl("AboutPage.qml"))
            }
            MenuItem {
                text: "Einstellungen"
                onClicked: pageStack.push(Qt.resolvedUrl("SettingsPage.qml"))
            }
            MenuItem {
                visible: page.ready && app.trackCount > 0
                enabled: !Backend.busy
                text: "Liste leeren"
                onClicked: Remorse.popupAction(page, "Liste wird geleert", function() {
                    page.clearList()
                })
            }
            MenuItem {
                visible: page.ready && app.artistAlbums.length > 0
                text: "Alben von " + app.artistName
                onClicked: pageStack.push(Qt.resolvedUrl("AlbumsPage.qml"), { "mainPage": page })
            }
            MenuItem {
                visible: page.ready && app.okCount < app.trackCount
                enabled: !Backend.busy
                text: page.selectedCount > 0 ? "Auswahl aufheben" : "Alle auswählen"
                onClicked: page.selectAll(page.selectedCount === 0)
            }
            MenuItem {
                visible: page.ready && Clipboard.hasText
                text: "Link aus der Zwischenablage laden"
                enabled: !Backend.busy
                onClicked: page.loadLink(Clipboard.text)
            }
        }

        header: Column {
            width: list.width
            spacing: Theme.paddingMedium

            PageHeader {
                title: "Klangfänger"
                description: app.albumTitle
            }

            // --- first start: set up spotDL ---
            Column {
                width: parent.width
                spacing: Theme.paddingLarge
                visible: !page.ready

                Label {
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2*x
                    wrapMode: Text.WordWrap
                    color: Theme.highlightColor
                    text: "Klangfänger lädt die Titel von Spotify-Links herunter. Spotify liefert nur die Angaben "
                          + "zu den Titeln, die Musik selbst kommt von YouTube Music.\n\n"
                          + "Dafür wird einmalig das Programm spotDL eingerichtet. Das lädt etwa 60 MB herunter, "
                          + "belegt etwa 220 MB und dauert einige Minuten."
                }

                Button {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: Backend.setupStatus === Backend.NotInstalled
                    text: "Einrichten"
                    onClicked: Backend.setup()
                }

                BusyIndicator {
                    anchors.horizontalCenter: parent.horizontalCenter
                    size: BusyIndicatorSize.Large
                    running: Backend.setupStatus === Backend.Installing
                    visible: running
                }

                Label {
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2*x
                    wrapMode: Text.WordWrap
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.secondaryHighlightColor
                    visible: text.length > 0
                    text: Backend.setupLine
                }

                Label {
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2*x
                    wrapMode: Text.WordWrap
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.errorColor
                    visible: text.length > 0
                    text: Backend.setupError
                }
            }

            // --- link input ---
            TextField {
                id: urlField
                width: parent.width
                visible: page.ready
                label: "Spotify-Link (Titel, Album, Playlist oder Künstler)"
                placeholderText: "Spotify-Link einfügen"
                inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                text: settings.lastUrl
                Connections {
                    target: settings
                    onLastUrlChanged: urlField.text = settings.lastUrl
                }
                EnterKey.enabled: text.trim().length > 0 && !Backend.busy
                EnterKey.iconSource: "image://theme/icon-m-enter-accept"
                EnterKey.onClicked: {
                    focus = false
                    page.loadLink(text)
                }
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2*x
                visible: page.ready && !Deno.effectivePath
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryHighlightColor
                text: "Tipp: Mit der YouTube-Zusatzkomponente aus den Einstellungen klappen die Downloads zuverlässiger."
            }

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.paddingMedium
                visible: page.ready

                Button {
                    visible: !Backend.busy
                    enabled: urlField.text.trim().length > 0
                    text: "Titel laden"
                    onClicked: page.loadLink(urlField.text)
                }
                Button {
                    visible: !Backend.busy && app.trackCount > 0 && app.okCount < app.trackCount
                    text: page.selectedCount > 0 ? "Laden (" + page.selectedCount + ")" : "Alle laden"
                    onClicked: page.selectedCount > 0 ? page.downloadSelected() : page.downloadAll()
                }
                Button {
                    visible: Backend.busy && Backend.command !== "status"
                    text: "Abbrechen"
                    onClicked: Backend.cancel()
                }
            }

            BusyIndicator {
                anchors.horizontalCenter: parent.horizontalCenter
                size: BusyIndicatorSize.Medium
                running: Backend.busy && (Backend.command === "list" || Backend.command === "artist")
                visible: running
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2*x
                visible: page.ready && (Backend.busy || app.trackCount > 0)
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.secondaryHighlightColor
                text: {
                    if (Backend.busy && Backend.command === "list")
                        return "Titelliste wird von Spotify geholt… das kann ein, zwei Minuten dauern."
                    if (Backend.busy && Backend.command === "artist")
                        return "Alben werden von Spotify geholt…"
                    if (app.trackCount === 0)
                        return ""
                    return app.okCount + " von " + app.trackCount + " Titeln vorhanden"
                            + (Backend.busy && page.logLine ? "\n" + page.logLine : "")
                            + (!Backend.busy && page.selectedCount === 0 && app.okCount < app.trackCount
                               ? "\nZum Auswählen einzelne Titel antippen." : "")
                }
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2*x
                visible: text.length > 0
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.errorColor
                text: page.errorText
            }

            Item { width: 1; height: Theme.paddingSmall }
        }

        delegate: ListItem {
            id: item
            contentHeight: Math.max(Theme.itemSizeMedium, textColumn.height + 2*Theme.paddingSmall)
            enabled: !Backend.busy || model.state === "ok"
            readonly property bool marked: model.selected && model.state !== "ok"
            highlighted: down || menuOpen || marked

            menu: ContextMenu {
                MenuItem {
                    visible: model.state === "ok" && !!model.file
                    text: "Abspielen"
                    onClicked: Qt.openUrlExternally("file://" + model.file)
                }
                MenuItem {
                    visible: model.state === "ok" && !!model.file
                    text: "Kopieren"
                    onClicked: fileActions.transfer(model.file, false)
                }
                MenuItem {
                    visible: model.state === "ok" && !!model.file
                    text: "Verschieben"
                    onClicked: fileActions.transfer(model.file, true)
                }
                MenuItem {
                    visible: model.state === "ok" && !!model.file
                    text: "Löschen"
                    onClicked: fileActions.remove(page, model.file)
                }
                MenuItem {
                    visible: model.state !== "ok" && !Backend.busy
                    text: "Herunterladen"
                    onClicked: page.retry(model.url)
                }
                MenuItem {
                    visible: model.state !== "ok" && !Backend.busy
                    text: "Selbst auf YouTube aussuchen"
                    onClicked: pageStack.push(Qt.resolvedUrl("CandidatesPage.qml"), {
                        "trackUrl": model.url, "trackName": model.name,
                        "trackArtists": model.artists, "trackDuration": model.duration
                    })
                }
            }

            onClicked: {
                if (model.state === "ok" && model.file) {
                    Qt.openUrlExternally("file://" + model.file)
                } else {
                    tracks.setProperty(index, "selected", !model.selected)
                    page.updateCounts()
                }
            }

            Column {
                id: textColumn
                x: Theme.horizontalPageMargin
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 2*Theme.horizontalPageMargin - stateLabel.width - Theme.paddingMedium

                Label {
                    width: parent.width
                    truncationMode: TruncationMode.Fade
                    color: item.highlighted ? Theme.highlightColor : Theme.primaryColor
                    text: (model.number > 0 ? model.number + ". " : "") + model.name
                }
                Label {
                    width: parent.width
                    truncationMode: TruncationMode.Fade
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryColor
                    text: model.artists + " · " + page.formatDuration(model.duration)
                }
            }

            Label {
                id: stateLabel
                anchors {
                    right: parent.right
                    rightMargin: Theme.horizontalPageMargin
                    verticalCenter: parent.verticalCenter
                }
                font.pixelSize: Theme.fontSizeSmall
                color: model.state === "missing" && !item.marked ? Theme.errorColor
                     : model.state === "ok" ? Theme.highlightColor : Theme.secondaryHighlightColor
                text: model.state === "ok" ? "✓"
                    : model.state === "busy" && Backend.busy ? model.stage
                    : item.marked ? "ausgewählt"
                    : model.state === "missing" ? "fehlt" : ""
            }
        }

        VerticalScrollDecorator { }
    }
}
