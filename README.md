# Klangfänger

Downloads the tracks of Spotify links (tracks, albums, playlists, artists) on Sailfish OS (`harbour-klangfaenger`) with [spotDL](https://github.com/spotDL/spotify-downloader). Spotify only provides the track information; the audio comes from YouTube Music.

- Track list with the state of each track; choose single tracks or load all.
- Queue for several albums or playlists; an artist's releases on a second page.
- Formats Opus, M4A and MP3 (MP3 needs a static ffmpeg that the settings can download).
- Share target: share a Spotify link from the browser to the app.
- Copy, move and delete downloaded tracks.

On first start the app sets up spotDL and [yt-dlp](https://github.com/yt-dlp/yt-dlp) with pip in a Python venv in `~/.local/share/io.github.trullof/harbour-klangfaenger/` (about 220 MB). YouTube downloads work best with [Deno](https://deno.com), which the app can download, or take from Filmfänger. No Spotify account is needed. The user interface is in German and English (English for every system language other than German).

Please respect copyright and the terms of the services; use the app only for music you are allowed to download.

## Build

Sailfish SDK, target `SailfishOS-5.1.0.11-aarch64`:

```
sfdk build
```

Needs Python 3.11 or newer on the phone (Sailfish OS 5).

## License

MIT (see `COPYING`). spotDL (MIT), yt-dlp (Unlicense), Deno (MIT) and ffmpeg are downloaded at run time and are not part of the package. Not affiliated with Spotify or YouTube.
