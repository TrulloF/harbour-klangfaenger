import QtQuick 2.0
import Sailfish.Silica 1.0
import io.github.trullof 1.0
import harbour.klangfaenger 1.0
import "pages"
import "components"

ApplicationWindow {
    id: app

    readonly property var layouts: [
        "{album}/{track-number} - {title}.{output-ext}",
        "{album-artist}/{album}/{track-number} - {title}.{output-ext}",
        "{artists} - {title}.{output-ext}"
    ]

    // shared with the cover
    property string albumTitle: ""
    property int trackCount: 0
    property int okCount: 0

    // Albums of an artist, on the page attached to the right of the main
    // page. wantedArtistUrl: the artist of the last artist link, or of the
    // album in the track list; artistUrl: whose albums artistAlbums holds.
    property string wantedArtistUrl: ""
    property string artistUrl: ""
    property string artistName: ""
    property var artistAlbums: []
    property string albumsRequestUrl: ""
    property string albumsError: ""

    function requestAlbums(url) {
        if (Backend.albumsBusy) {
            return
        }
        albumsRequestUrl = url
        albumsError = ""
        artistUrl = ""
        artistName = ""
        artistAlbums = []
        Backend.listAlbums(url)
    }

    // Links waiting for the running job, each {url, name, detail, cover}. MainPage
    // fetches and downloads them one after the other. Stored in the settings
    // (savedQueue) with the entry in progress first, so after a restart that
    // one comes first again; the queue then waits for "Starten".
    property var queue: []
    // the queued entry being fetched and downloaded now, or null; it stays
    // visible in the queue section until its download has ended
    property var currentQueued: null
    property bool queueRestored: false

    function saveQueue() {
        if (!queueRestored) {
            return
        }
        var all = (currentQueued ? [currentQueued] : []).concat(queue)
        settings.savedQueue = all.length > 0 ? JSON.stringify(all) : ""
    }

    onQueueChanged: saveQueue()
    onCurrentQueuedChanged: saveQueue()

    Component.onCompleted: {
        var restored = []
        try {
            var parsed = settings.savedQueue ? JSON.parse(settings.savedQueue) : []
            for (var i = 0; i < parsed.length; ++i) {
                var e = parsed[i]
                if (e && typeof e.url === "string" && /^https:\/\/open\.spotify\.com\//.test(e.url)) {
                    var only = Array.isArray(e.only) ? e.only.filter(function(u) {
                        return typeof u === "string" && /^https:\/\/open\.spotify\.com\//.test(u)
                    }) : []
                    restored.push({ "url": e.url, "name": String(e.name || ""), "detail": String(e.detail || ""),
                                    "cover": String(e.cover || ""), "only": only })
                }
            }
        } catch (err) {
            console.warn("stored queue unreadable:", err)
        }
        queue = restored
        queueRestored = true
        saveQueue()
    }

    function queueIndex(url) {
        for (var i = 0; i < queue.length; ++i) {
            if (queue[i].url === url) {
                return i
            }
        }
        return -1
    }

    function enqueue(url, name, detail, cover) {
        if (queueIndex(url) < 0) {
            queue = queue.concat([{ "url": url, "name": name || "", "detail": detail || linkKind(url),
                                    "cover": cover || "" }])
        }
    }

    // what a pasted or shared link is, for the queue
    function linkKind(url) {
        if (/\/playlist\//.test(url)) return qsTr("Playlist (Link)")
        if (/\/track\//.test(url)) return qsTr("Einzelner Titel (Link)")
        return qsTr("Album (Link)")
    }

    function dequeue(url) {
        var i = queueIndex(url)
        if (i >= 0) {
            var copy = queue.slice()
            copy.splice(i, 1)
            queue = copy
        }
    }

    // Stop the whole queue: the main page cancels the job, puts the album in
    // progress back to the front, and the queue waits for "Starten" again.
    // An album that was started by hand goes to the front, too.
    property bool stopping: false

    function stopQueue() {
        if (!Backend.busy) {
            return
        }
        if (queue.length === 0 && !currentQueued) {
            Backend.cancel()    // no queue, nothing to keep
            return
        }
        stopping = true
        // a track picked on YouTube cannot wait in the queue: let it finish
        if (Backend.command !== "pick") {
            Backend.cancel()
        }
    }

    function takeQueued() {
        var first = queue[0]
        queue = queue.slice(1)
        return first
    }

    // ~/.config/io.github.trullof/harbour-klangfaenger/harbour-klangfaenger.conf; dconf up to 0.4.8
    AppSettings {
        id: settings
        dconfPath: "/apps/harbour-klangfaenger"
        property string musicDir: ""
        property string format: "opus"
        property int layout: 0
        property string lastUrl: ""
        property string savedQueue: ""      // JSON list of queue entries
    }

    FileActions { id: fileActions } // copy, move, delete

    function musicDir() {
        return settings.musicDir ? settings.musicDir : Backend.defaultMusicDir
    }

    function downloadOptions() {
        return {
            "dir": musicDir(),
            "output": layouts[settings.layout] || layouts[0],
            "format": settings.format,
            "deno": Deno.effectivePath,
            "ffmpeg": settings.format === "mp3" ? Backend.mp3Ffmpeg : "/usr/bin/ffmpeg"
        }
    }

    // MP3 needs the extra ffmpeg from the settings
    readonly property bool formatReady: settings.format !== "mp3" || !!Backend.mp3Ffmpeg

    initialPage: Component { MainPage { } }
    cover: Qt.resolvedUrl("cover/CoverPage.qml")
    allowedOrientations: defaultAllowedOrientations
    _defaultPageOrientations: Orientation.All // pages are portrait only otherwise
}
