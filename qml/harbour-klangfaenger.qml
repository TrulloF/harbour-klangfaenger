import QtQuick 2.0
import Sailfish.Silica 1.0
import Nemo.Configuration 1.0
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

    // the last artist link, until the list is cleared or the app closed
    property string artistName: ""
    property var artistAlbums: []

    ConfigurationGroup {
        id: settings
        path: "/apps/harbour-klangfaenger"
        property string musicDir: ""
        property string format: "opus"
        property int layout: 0
        property string lastUrl: ""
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
}
