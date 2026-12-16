import QtQuick 2.0
import Sailfish.Silica 1.0
import harbour.klangfaenger 1.0

// YouTube results for a track spotDL did not find; the chosen one is
// downloaded with the Spotify tags of the track.
Page {
    id: page

    property string trackUrl
    property string trackName
    property string trackArtists
    property int trackDuration
    property bool searching: true

    ListModel { id: results }

    function formatDuration(seconds) {
        var s = Math.round(seconds)
        var m = Math.floor(s / 60)
        s = s % 60
        return m + ":" + (s < 10 ? "0" : "") + s
    }

    Connections {
        target: Backend
        onEvent: {
            if (event.event === "candidates" && event.url === page.trackUrl) {
                results.clear()
                for (var i = 0; i < event.candidates.length; ++i) {
                    var c = event.candidates[i]
                    results.append({ "ytId": c.id, "title": c.title, "channel": c.channel,
                                     "duration": c.duration, "diff": c.diff, "fits": c.fits })
                }
            }
        }
        onJobFinished: {
            if (command === "candidates") {
                page.searching = false
            }
        }
    }

    Component.onCompleted: Backend.findCandidates(trackUrl, Deno.effectivePath)

    SilicaListView {
        anchors.fill: parent
        model: results

        header: Column {
            width: parent.width
            PageHeader {
                title: page.trackName
                description: page.trackArtists + " · " + page.formatDuration(page.trackDuration)
            }
            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2*x
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.secondaryHighlightColor
                text: "Tippe auf das passende Video. Achte auf die Länge: weicht sie stark ab, "
                      + "ist es oft eine Live-Aufnahme oder ein Musikvideo mit Vorspann."
            }
            Item { width: 1; height: Theme.paddingMedium }
        }

        delegate: ListItem {
            contentHeight: Theme.itemSizeMedium
            enabled: !Backend.busy
            onClicked: {
                if (!app.formatReady) return
                Backend.pick(app.downloadOptions(), page.trackUrl, model.ytId)
                pageStack.pop()
            }

            Column {
                x: Theme.horizontalPageMargin
                width: parent.width - 2*x
                anchors.verticalCenter: parent.verticalCenter
                Label {
                    width: parent.width
                    truncationMode: TruncationMode.Fade
                    color: model.fits ? Theme.highlightColor : Theme.primaryColor
                    text: model.title
                }
                Label {
                    width: parent.width
                    truncationMode: TruncationMode.Fade
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryColor
                    text: model.channel + " · " + page.formatDuration(model.duration)
                          + (model.diff === 0 ? " · gleiche Länge"
                             : " · " + (model.diff > 0 ? "+" : "") + model.diff + " s")
                }
            }
        }

        ViewPlaceholder {
            enabled: !page.searching && results.count === 0
            text: "Nichts gefunden"
        }

        BusyIndicator {
            anchors.centerIn: parent
            size: BusyIndicatorSize.Large
            running: page.searching
        }

        VerticalScrollDecorator { }
    }
}
