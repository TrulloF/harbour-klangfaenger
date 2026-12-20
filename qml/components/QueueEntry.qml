import QtQuick 2.0
import Sailfish.Silica 1.0

// One entry of the queue ({url, name, detail, cover}), drawn like a release on
// the albums page, so it does not look like a track of the list below.
ListItem {
    id: item

    property var entry
    property bool running: false
    property string statusText: ""
    property string fallbackName: ""

    contentHeight: Theme.itemSizeLarge

    function kindIcon(url) {
        if (/\/playlist\//.test(url)) return "image://theme/icon-m-media-playlists"
        if (/\/track\//.test(url)) return "image://theme/icon-m-music"
        return "image://theme/icon-m-media-albums"
    }

    Image {
        id: cover
        x: Theme.horizontalPageMargin
        anchors.verticalCenter: parent.verticalCenter
        width: height
        height: item.contentHeight - 2*Theme.paddingSmall
        sourceSize.height: height
        asynchronous: true
        fillMode: Image.PreserveAspectFit
        source: entry && entry.cover ? entry.cover : ""
        visible: status === Image.Ready
    }

    Rectangle {
        anchors.fill: cover
        visible: !cover.visible
        color: Theme.rgba(Theme.highlightBackgroundColor, 0.15)
        Image {
            anchors.centerIn: parent
            source: entry ? item.kindIcon(entry.url) + "?" + Theme.highlightColor : ""
        }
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
            color: item.running || item.highlighted ? Theme.highlightColor : Theme.primaryColor
            text: (item.running ? "▶ " : "") + (!entry ? ""
                  : entry.name || item.fallbackName
                    || entry.url.replace(/^https:\/\/open\.spotify\.com\//, ""))
        }
        Label {
            width: parent.width
            visible: text.length > 0
            truncationMode: TruncationMode.Fade
            textFormat: Text.PlainText
            font.pixelSize: Theme.fontSizeExtraSmall
            color: item.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
            text: entry ? entry.detail : ""
        }
        Label {
            width: parent.width
            visible: text.length > 0
            truncationMode: TruncationMode.Fade
            font.pixelSize: Theme.fontSizeExtraSmall
            color: Theme.secondaryHighlightColor
            text: item.statusText
        }
    }
}
