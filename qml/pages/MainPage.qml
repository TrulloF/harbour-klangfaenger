import QtQuick 2.0
import Sailfish.Silica 1.0
import harbour.klangfaenger 1.0
import "../components"

Page {
    id: page

    property string errorText: ""
    property string logLine: ""
    readonly property bool ready: Backend.setupStatus === Backend.Ready

    ListModel { id: tracks }

    // all rows of a track: a playlist can hold it more than once
    function rowsOf(url) {
        var rows = []
        for (var i = 0; i < tracks.count; ++i) {
            if (tracks.get(i).url === url) {
                rows.push(i)
            }
        }
        return rows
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
            errorText = qsTr("Das ist kein Spotify-Link.")
            return
        }
        errorText = ""
        if (Backend.busy && !/\/artist\/[A-Za-z0-9]+/.test(url)) {
            // a track list cannot be fetched beside a job: it waits
            app.enqueue(url, "", "")
            return
        }
        if (/\/artist\/[A-Za-z0-9]+/.test(url)) {
            // the track list stays until an album is chosen
            app.wantedArtistUrl = url
            albumsPending = true
            if (app.artistUrl !== url) {
                app.requestAlbums(url)
            }
            updateAttached()
            return
        }
        settings.lastUrl = url
        tracks.clear()
        app.albumTitle = ""
        updateCounts()
        Backend.listTracks(url)
    }

    // --- queue (app.queue) ---
    // The link of the queued album in progress: its list is fetched, then
    // the status tells what is missing, then everything missing is loaded.
    property string autoUrl: ""

    function isArtistLink(url) {
        return /\/artist\/[A-Za-z0-9]+/.test(url)
    }

    // a link that can be queued now, or ""
    function queueableLink(text) {
        var url = spotifyLink(text)
        return url && !isArtistLink(url) && url !== settings.lastUrl && app.queueIndex(url) < 0 ? url : ""
    }

    function startNextQueued() {
        app.currentQueued = null
        while (app.queue.length > 0 && !Backend.busy) {
            var next = app.takeQueued()
            loadLink(next.url)
            if (Backend.busy && Backend.command === "list") {
                autoUrl = settings.lastUrl
                app.currentQueued = next
                return
            }
        }
    }

    // The albums page is attached to the right (swipe left) as soon as there
    // is an artist. After an artist link it opens by itself once its albums
    // have arrived (albumsPending).
    property bool albumsPending: false

    function updateAttached() {
        if (status !== PageStatus.Active || pageStack.busy) {
            return
        }
        var want = ready && !!app.wantedArtistUrl
        var attached = !!pageStack.nextPage(page)
        if (want && !attached) {
            pageStack.pushAttached(Qt.resolvedUrl("AlbumsPage.qml"), { "mainPage": page })
        } else if (!want && attached) {
            pageStack.popAttached()
            return
        }
        if (want && albumsPending && app.artistUrl === app.wantedArtistUrl) {
            albumsPending = false
            pageStack.navigateForward()
        }
    }

    onStatusChanged: updateAttached()

    Connections {
        target: pageStack
        onBusyChanged: page.updateAttached()
    }

    Connections {
        target: app
        onWantedArtistUrlChanged: page.updateAttached()
    }

    // a Spotify link shared from the browser or another app (ShareReceiver):
    // it is loaded once spotDL is set up and nothing else runs
    function loadSharedLink() {
        if (ready && !Backend.busy && shareReceiver.hasPending) {
            loadLink(shareReceiver.takePending())
        }
    }

    onReadyChanged: {
        loadSharedLink()
        updateAttached()
    }

    Connections {
        target: shareReceiver
        onPendingChanged: {
            if (shareReceiver.hasPending) {
                app.activate()
                var url = page.queueableLink(shareReceiver.pendingUrl)
                if (url && ((Backend.busy && Backend.command !== "status") || app.queue.length > 0)) {
                    shareReceiver.takePending()
                    app.enqueue(url, "", "")
                    return
                }
                if (Backend.busy) {
                    page.errorText = qsTr("Der geteilte Link wird geladen, sobald der laufende Vorgang fertig ist.")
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
            errorText = qsTr("Für MP3 muss erst die MP3-Unterstützung in den Einstellungen geladen werden.")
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
        app.wantedArtistUrl = ""
        app.artistUrl = ""
        app.artistName = ""
        app.artistAlbums = []
        albumsPending = false
        errorText = ""
        updateCounts()
    }

    // the tracks of the running download, empty for all; see stopQueue()
    property var downloadOnly: []

    function startDownload(urls) {
        errorText = ""
        if (!checkFormat()) return
        downloadOnly = urls
        Backend.download(app.downloadOptions(), urls)
    }

    function downloadAll() {
        startDownload([])
    }

    // A queued album: everything that is missing, or what was asked for when
    // it was started by hand and stopped.
    function downloadQueued() {
        var only = app.currentQueued && app.currentQueued.only ? app.currentQueued.only : []
        if (only.length === 0) {
            if (app.okCount < app.trackCount) downloadAll()
            return
        }
        for (var i = 0; i < tracks.count; ++i) {
            if (only.indexOf(tracks.get(i).url) >= 0) tracks.setProperty(i, "selected", true)
        }
        updateCounts()
        downloadSelected()
    }

    // the download started by hand as a queue entry
    function manualEntry() {
        return { "url": settings.lastUrl, "name": app.albumTitle, "cover": "", "only": downloadOnly,
                 "detail": downloadOnly.length > 0 ? qsTr("%1 ausgewählt").arg(downloadOnly.length)
                                                   : app.linkKind(settings.lastUrl) }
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
        var urls = selectedUrls()
        // an empty list would mean all tracks
        if (urls.length > 0) startDownload(urls)
    }

    function retry(url) {
        startDownload([url])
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
                // the artist of this album, for the albums page; an album
                // chosen there keeps that artist (compilations have others)
                var fromList = false
                for (i = 0; i < app.artistAlbums.length; ++i) {
                    fromList = fromList || app.artistAlbums[i].url === settings.lastUrl
                }
                if (!fromList && event.tracks.length > 0 && event.tracks[0].artistId) {
                    app.wantedArtistUrl = "https://open.spotify.com/artist/" + event.tracks[0].artistId
                }
                var names = Object.keys(albums)
                app.albumTitle = names.length === 1 ? names[0]
                               : qsTr("%1 Titel aus %2 Alben").arg(event.tracks.length).arg(names.length)
                updateCounts()
                break
            case "albums":
                app.artistUrl = app.albumsRequestUrl
                app.artistName = event.artist
                app.artistAlbums = event.albums
                updateAttached()
                break
            case "albumsError":
                app.albumsError = event.message
                albumsPending = false
                break
            case "albumsFailed":
                if (!app.albumsError) {
                    app.albumsError = qsTr("Die Alben konnten nicht gelesen werden.")
                }
                albumsPending = false
                break
            case "state":
                rowsOf(event.url).forEach(function(index) {
                    // "fehlt" is for tracks that could not be downloaded, not
                    // for those nobody has asked for yet
                    tracks.setProperty(index, "state",
                                       event.state === "missing" && Backend.command === "status" ? "" : event.state)
                    tracks.setProperty(index, "stage", event.state === "busy" ? qsTr("Wartet") : "")
                    if (event.file) {
                        tracks.setProperty(index, "file", event.file)
                    }
                })
                updateCounts()
                break
            case "stage":
                rowsOf(event.url).forEach(function(index) {
                    tracks.setProperty(index, "stage", event.stage)
                })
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
            if (app.stopping) {
                app.stopping = false
                autoUrl = ""
                var stopped = app.currentQueued || (command === "download" ? manualEntry() : null)
                // not when its download was just complete
                if (stopped && !(ok && command === "download")) {
                    app.queue = [stopped].concat(app.queue.filter(function(e) { return e.url !== stopped.url }))
                }
                app.currentQueued = null
                if (ok && command === "list") {
                    Backend.status(app.musicDir(), settings.format)
                }
                return
            }
            if (!ok && command !== "status" && !errorText) {
                errorText = qsTr("Abgebrochen oder fehlgeschlagen.")
            }
            if (ok && command === "list") {
                // which of the tracks are already there
                Backend.status(app.musicDir(), settings.format)
            } else if (command === "list" && autoUrl) {
                autoUrl = ""
                startNextQueued()
            } else if (command === "status" && autoUrl) {
                // a queued album: load everything that is missing
                autoUrl = ""
                if (ok) {
                    downloadQueued()
                }
                if (!Backend.busy) {
                    startNextQueued()
                }
            } else if (command === "download" || command === "pick") {
                startNextQueued()
            } else if (!autoUrl && app.currentQueued && !Backend.busy) {
                app.currentQueued = null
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

    // --- bar at the bottom ---
    // There while something can be loaded or cancelled. The check for present
    // tracks (status) follows a fetched list and leaves the bar as it is.
    readonly property bool checking: Backend.busy && Backend.command === "status"
    readonly property bool working: Backend.busy && !checking
    readonly property bool barWanted: ready && (working || app.okCount < app.trackCount)
    onBarWantedChanged: updateBar()
    onCheckingChanged: updateBar()

    function updateBar() {
        if (!checking) {
            actionBar.open = barWanted
        }
    }

    SilicaListView {
        id: list
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            bottom: actionBar.top
        }
        clip: actionBar.height > 0
        model: page.ready ? tracks : null

        // ListView lets a growing header (queue, messages) grow upwards out
        // of view and keeps the first track in place: at the top, stay there.
        property bool keepTop: true
        onMovementEnded: keepTop = contentY - originY < Theme.paddingLarge
        onOriginYChanged: if (keepTop) keepTopTimer.restart()
        Timer {
            id: keepTopTimer
            interval: 0
            onTriggered: list.positionViewAtBeginning()
        }

        PullDownMenu {
            MenuItem {
                text: qsTr("Einstellungen")
                onClicked: pageStack.push(Qt.resolvedUrl("SettingsPage.qml"))
            }
            MenuItem {
                visible: page.ready && app.trackCount > 0
                enabled: !Backend.busy
                text: qsTr("Liste leeren")
                onClicked: Remorse.popupAction(page, qsTr("Liste wird geleert"), function() {
                    page.clearList()
                })
            }
            MenuItem {
                visible: page.ready && app.okCount < app.trackCount
                enabled: !Backend.busy
                text: page.selectedCount > 0 ? qsTr("Auswahl aufheben") : qsTr("Alle auswählen")
                onClicked: page.selectAll(page.selectedCount === 0)
            }
            MenuItem {
                readonly property string link: Clipboard.hasText ? page.spotifyLink(Clipboard.text) : ""

                // dimmed without a link; while a job runs, loadLink() puts it into the queue
                visible: page.ready
                enabled: !!link && (!Backend.busy || (Backend.command !== "status"
                                                     && (page.isArtistLink(link)
                                                         || !!page.queueableLink(link))))
                text: Backend.busy && !page.isArtistLink(link)
                      ? qsTr("Link aus der Zwischenablage später laden") : qsTr("Link aus der Zwischenablage laden")
                onClicked: page.loadLink(link)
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
                    text: qsTr("Klangfänger lädt die Titel von Spotify-Links herunter. Spotify liefert nur die Angaben zu den Titeln, die Musik selbst kommt von YouTube Music.")
                          + "\n\n" + qsTr("Dafür wird einmalig das Programm spotDL eingerichtet. Das lädt etwa 60 MB herunter, belegt etwa 220 MB und dauert einige Minuten.")
                }

                Button {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: Backend.setupStatus === Backend.NotInstalled
                    text: qsTr("Einrichten")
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
                label: qsTr("Spotify-Link (Titel, Album, Playlist oder Künstler)")
                placeholderText: qsTr("Spotify-Link einfügen")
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

                // takes the copied link, dimmed without a new one; the field
                // keeps the last link, so it is replaced
                rightItem: IconButton {
                    readonly property string link: Clipboard.hasText ? page.spotifyLink(Clipboard.text) : ""

                    width: icon.width + 2 * Theme.paddingMedium
                    height: icon.height
                    enabled: !!link && link !== urlField.text.trim()
                    icon.source: "image://theme/icon-m-clipboard"
                    onClicked: urlField.text = link
                }
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2*x
                visible: page.ready && !Deno.effectivePath
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryHighlightColor
                text: qsTr("Tipp: Mit der YouTube-Zusatzkomponente aus den Einstellungen klappen die Downloads zuverlässiger.")
            }

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.paddingMedium
                visible: page.ready

                Button {
                    visible: !Backend.busy
                    enabled: urlField.text.trim().length > 0
                    text: qsTr("Titel laden")
                    onClicked: page.loadLink(urlField.text)
                }
                Button {
                    visible: Backend.busy && Backend.command !== "status" && !!page.queueableLink(urlField.text)
                    text: qsTr("Später laden")
                    onClicked: {
                        app.enqueue(page.queueableLink(urlField.text), "", "")
                        urlField.text = settings.lastUrl
                    }
                }
            }

            BusyIndicator {
                anchors.horizontalCenter: parent.horizontalCenter
                size: BusyIndicatorSize.Medium
                running: (Backend.busy && Backend.command === "list") || (Backend.albumsBusy && page.albumsPending)
                visible: running
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2*x
                // progress and the hint on selecting are in the bar at the bottom
                visible: text.length > 0
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.secondaryHighlightColor
                text: {
                    if (!page.ready)
                        return ""
                    if (Backend.busy && Backend.command === "list")
                        return qsTr("Titelliste wird von Spotify geholt… das kann ein, zwei Minuten dauern.")
                    if (Backend.albumsBusy && page.albumsPending)
                        return qsTr("Alben werden von Spotify geholt…")
                    if (app.trackCount > 0 && app.okCount === app.trackCount)
                        return qsTr("%1 von %2 Titeln vorhanden").arg(app.okCount).arg(app.trackCount)
                    return ""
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

            Column {
                width: parent.width
                visible: page.ready && (app.queue.length > 0 || !!app.currentQueued)

                SectionHeader {
                    readonly property int count: app.queue.length + (app.currentQueued ? 1 : 0)
                    text: count === 1 ? qsTr("Warteschlange: 1 Album") : qsTr("Warteschlange: %1 Alben").arg(count)
                }

                Label {
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2*x
                    visible: app.queue.length > 0
                    wrapMode: Text.WordWrap
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryHighlightColor
                    text: Backend.busy
                          ? qsTr("Die Alben werden nacheinander vollständig geladen.")
                          : qsTr("Die Alben warten. Mit „Starten“ geht es los.")
                }

                // the queued entry in progress: it stays here until it is done
                QueueEntry {
                    visible: !!app.currentQueued
                    entry: app.currentQueued
                    running: true
                    fallbackName: app.albumTitle
                    statusText: Backend.busy && Backend.command === "list" ? qsTr("Titelliste wird geholt")
                              : Backend.busy && Backend.command === "download"
                                ? qsTr("Lädt, %1 von %2 Titeln vorhanden").arg(app.okCount).arg(app.trackCount)
                              : qsTr("Läuft")
                    menu: ContextMenu {
                        MenuItem {
                            text: app.queue.length > 0 ? qsTr("Überspringen") : qsTr("Abbrechen")
                            onClicked: Backend.cancel()
                        }
                    }
                }

                Repeater {
                    model: app.queue

                    QueueEntry {
                        entry: modelData
                        statusText: qsTr("Wartet")
                        menu: ContextMenu {
                            MenuItem {
                                text: qsTr("Entfernen")
                                onClicked: app.dequeue(modelData.url)
                            }
                        }
                    }
                }

                ButtonLayout {
                    Button {
                        visible: !Backend.busy
                        text: qsTr("Starten")
                        onClicked: {
                            page.errorText = ""
                            if (page.checkFormat()) page.startNextQueued()
                        }
                    }
                    Button {
                        visible: Backend.busy
                        enabled: !app.stopping
                        text: qsTr("Anhalten")
                        onClicked: app.stopQueue()
                    }
                    Button {
                        visible: app.queue.length > 0
                        text: qsTr("Warteschlange leeren")
                        onClicked: Remorse.popupAction(page, qsTr("Warteschlange wird geleert"), function() {
                            app.queue = []
                        })
                    }
                }

                SectionHeader {
                    visible: tracks.count > 0
                    text: app.albumTitle ? qsTr("Titel von „%1“").arg(app.albumTitle) : qsTr("Titel")
                }
            }

            Item { width: 1; height: Theme.paddingSmall }
        }

        delegate: ListItem {
            id: item
            contentHeight: Math.max(Theme.itemSizeMedium, textColumn.height + 2*Theme.paddingSmall)
            enabled: !Backend.busy || model.state === "ok"
            readonly property bool marked: model.selected && model.state !== "ok"
            highlighted: down || menuOpen || marked

            CountdownRow {
                countdowns: fileActions.countdowns
                owner: page
                path: model.file
                target: item.contentItem
            }

            menu: ContextMenu {
                MenuItem {
                    visible: model.state === "ok" && !!model.file
                    text: qsTr("Abspielen")
                    onClicked: Qt.openUrlExternally("file://" + model.file)
                }
                MenuItem {
                    visible: model.state === "ok" && !!model.file
                    text: qsTr("Kopieren")
                    onClicked: fileActions.transfer(model.file, false)
                }
                MenuItem {
                    visible: model.state === "ok" && !!model.file
                    text: qsTr("Verschieben")
                    onClicked: fileActions.transfer(model.file, true)
                }
                MenuItem {
                    visible: model.state === "ok" && !!model.file
                    text: qsTr("Löschen")
                    onClicked: fileActions.remove(page, model.file)
                }
                MenuItem {
                    visible: model.state !== "ok" && !Backend.busy
                    text: qsTr("Herunterladen")
                    onClicked: page.retry(model.url)
                }
                MenuItem {
                    visible: model.state !== "ok" && !Backend.busy
                    text: qsTr("Selbst auf YouTube aussuchen")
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
                    : item.marked ? qsTr("ausgewählt")
                    : model.state === "missing" ? "fehlt" : ""
            }
        }

        VerticalScrollDecorator { }
    }

    // Not a DockedPanel: that one can be swiped away, and with it the only
    // way to cancel.
    Item {
        id: actionBar
        property bool open: false

        anchors.bottom: parent.bottom
        width: parent.width
        height: open ? Theme.itemSizeLarge : 0
        visible: height > 0
        clip: true
        Behavior on height { NumberAnimation { duration: 200; easing.type: Easing.InOutQuad } }

        PanelBackground {
            width: parent.width
            height: Theme.itemSizeLarge
        }

        // share of the tracks that are there
        Rectangle {
            visible: app.trackCount > 0
            width: parent.width * app.okCount / Math.max(1, app.trackCount)
            height: Theme.paddingSmall / 2
            color: Theme.highlightColor
            Behavior on width { NumberAnimation { duration: 200 } }
        }

        Item {
            width: parent.width
            height: Theme.itemSizeLarge

            Column {
                anchors {
                    left: parent.left
                    leftMargin: Theme.horizontalPageMargin
                    right: actionButton.left
                    rightMargin: Theme.paddingLarge
                    verticalCenter: parent.verticalCenter
                }
                Label {
                    width: parent.width
                    truncationMode: TruncationMode.Fade
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.highlightColor
                    text: page.working && Backend.command === "list" ? qsTr("Titelliste wird geholt")
                        : app.trackCount > 0 ? qsTr("%1 von %2 vorhanden").arg(app.okCount).arg(app.trackCount)
                        : qsTr("Läuft")
                }
                Label {
                    width: parent.width
                    visible: text.length > 0
                    truncationMode: TruncationMode.Fade
                    textFormat: Text.PlainText
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryHighlightColor
                    text: page.working ? page.logLine
                        : page.selectedCount > 0 ? qsTr("%1 ausgewählt").arg(page.selectedCount)
                        : qsTr("Titel antippen wählt sie aus")
                }
            }

            Button {
                id: actionButton
                anchors {
                    right: parent.right
                    rightMargin: Theme.horizontalPageMargin
                    verticalCenter: parent.verticalCenter
                }
                preferredWidth: Theme.buttonWidthSmall
                enabled: !page.checking && !app.stopping
                // with albums waiting, the next one starts after a cancelled one
                text: page.working ? (app.queue.length > 0 ? qsTr("Überspringen") : qsTr("Abbrechen"))
                    : page.selectedCount > 0 ? qsTr("Laden (%1)").arg(page.selectedCount) : qsTr("Alle laden")
                onClicked: {
                    if (page.working) {
                        Backend.cancel()
                    } else if (page.selectedCount > 0) {
                        page.downloadSelected()
                    } else {
                        page.downloadAll()
                    }
                }
            }
        }
    }
}
