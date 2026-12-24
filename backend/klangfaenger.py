"""Klangfaenger backend: Spotify links -> audio files, via spotDL and yt-dlp.

Runs inside the app's virtual environment (spotdl, yt-dlp and mutagen are
installed there). Talks to the app through JSON lines on stdout:

    {"event": "tracks", "tracks": [...], "saveFile": "..."}
    {"event": "albums", "artist": "...", "albums": [...]}
    {"event": "state", "url": "<spotify track url>", "state": "busy|ok|missing", "file": "..."}
    {"event": "log", "line": "..."}
    {"event": "candidates", "url": "...", "candidates": [...]}
    {"event": "error", "message": "..."}
    {"event": "finished"}

Based on spotdl-get.py (Windows): spotDL first, then a YouTube search with a
duration check for every track spotDL did not find, downloaded as
"youtube-url|spotify-url" so the file still gets the Spotify tags. Files are
matched to tracks by the Spotify URL that spotDL writes into the WOAS tag.
"""

import argparse
import json
import os
import re
import signal
import subprocess
import sys
import threading
import time
import unicodedata
from pathlib import Path

MAX_DURATION_DIFF = 4  # seconds between Spotify and YouTube
LIST_TIMEOUT = 240     # editorial Spotify playlists hang forever
ARTIST_TIMEOUT = 60    # takes about 5 s
STALL_SEARCH = 150     # s without output while spotDL looks for a song
STALL_TRANSFER = 600   # s without output while it downloads or converts
SEARCH_TIMEOUT = 90    # one YouTube search of the fallback

BIN = Path(sys.executable).parent
SPOTDL = BIN / "spotdl"

# The messages are German; every other app language gets English, as in the
# app's translations (the app passes its language in KLANGFAENGER_LANG).
GERMAN = os.environ.get("KLANGFAENGER_LANG", "de").startswith("de")


def tr(de, en):
    return de if GERMAN else en


ENV = dict(os.environ)
ENV["COLUMNS"] = "1000"          # keep spotDL's lines from wrapping
ENV["PYTHONIOENCODING"] = "utf-8"
ENV["LC_ALL"] = "en_US.UTF-8"

sys.stdout.reconfigure(encoding="utf-8", errors="replace", line_buffering=True)


def emit(event, **data):
    data["event"] = event
    print(json.dumps(data, ensure_ascii=False), flush=True)


def track_id(url):
    m = re.search(r"track[/:]([A-Za-z0-9]{22})", url or "")
    return m.group(1) if m else None


def norm(text):
    text = unicodedata.normalize("NFKD", text.casefold())
    text = "".join(c for c in text if not unicodedata.combining(c))
    return re.sub(r"[^a-z0-9ß]+", " ", text).strip()


def display_name(song):
    # how spotDL names a song in its output
    return f"{', '.join(song['artists'])} - {song['name']}"


def has_ipv4_route():
    try:
        with open("/proc/net/route") as f:
            return any(line.split()[1] == "00000000" for line in list(f)[1:])
    except (OSError, IndexError):
        return False


def ytdlp_args(deno):
    """Options for every yt-dlp run.

    Some of YouTube's stream servers get an IPv6 address on the J2's network
    that never answers, and yt-dlp does not fall back to IPv4: it retries the
    connection for minutes and fails (seen 2026-12-20). Over IPv4 the same
    download takes seconds. A network with IPv6 only keeps the default.
    """
    opts = []
    if has_ipv4_route():
        opts.append("--force-ipv4")
    if deno:
        opts += ["--js-runtimes", f"deno:{deno}"]
    return opts


def spotdl_options(args):
    opts = [
        "--output", args.output,
        "--format", args.format,
        # Opus: keep the YouTube audio as it is; other formats are converted,
        # "auto" keeps the bitrate of the source
        "--bitrate", "disable" if args.format == "opus" else "auto",
        "--ffmpeg", args.ffmpeg,
        "--log-level", "INFO",
        "--simple-tui",
    ]
    ytdlp = ytdlp_args(args.deno)
    if ytdlp:
        opts += ["--yt-dlp-args", " ".join(ytdlp)]
    return opts


def kill_group(proc):
    try:
        os.killpg(proc.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass


def run_logged(cmd, cwd=None, on_line=None):
    """Run spotDL and pass its lines on. Returns its exit code, or None when
    it hung and was stopped.

    spotDL can wait for a server that does not answer for half an hour,
    without any output and without using the CPU (seen on the J2 with a
    Google address over IPv6). When it is silent for too long, its whole
    process group is stopped, so the caller can go on with the next step.
    """
    # own process group: spotDL starts yt-dlp, ffmpeg and Deno
    proc = subprocess.Popen(cmd, cwd=cwd, env=ENV, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, encoding="utf-8",
                            errors="replace", start_new_session=True)
    last = {"time": time.monotonic(), "limit": STALL_SEARCH}
    hung = threading.Event()

    def watch():
        while proc.poll() is None:
            if time.monotonic() - last["time"] > last["limit"]:
                hung.set()
                kill_group(proc)
                return
            time.sleep(5)

    threading.Thread(target=watch, daemon=True).start()
    try:
        for line in proc.stdout:
            line = line.strip()
            if not line:
                continue
            last["time"] = time.monotonic()
            # downloading and converting a long track may take a while
            last["limit"] = STALL_TRANSFER if line.endswith(
                (": Downloading", ": Converting", ": Embedding metadata")) else STALL_SEARCH
            emit("log", line=line)
            if on_line:
                on_line(line)
    finally:
        if proc.poll() is None and hung.is_set():
            kill_group(proc)
    code = proc.wait()
    if hung.is_set():
        emit("log", line=tr("spotDL antwortet nicht mehr und wurde beendet",
                             "spotDL stopped responding and was ended"))
        return None
    return code


# --- track list --------------------------------------------------------------

def cmd_list(args):
    save_file = Path(args.save_file)
    save_file.parent.mkdir(parents=True, exist_ok=True)
    if save_file.exists():
        save_file.unlink()
    cmd = [str(SPOTDL), "save", *args.urls, "--save-file", str(save_file)]
    try:
        proc = subprocess.run(cmd, env=ENV, capture_output=True, encoding="utf-8",
                              errors="replace", timeout=LIST_TIMEOUT)
        for line in (proc.stdout + proc.stderr).splitlines():
            if line.strip():
                emit("log", line=line.strip())
    except subprocess.TimeoutExpired:
        emit("error", message=tr("Spotify antwortet nicht. Redaktionelle Spotify-Playlists "
                                 "(z. B. „Today's Top Hits“) gibt Spotify nicht heraus; "
                                 "eigene Playlists und Alben gehen.",
                                 "Spotify does not respond. Spotify does not hand out its editorial "
                                 "playlists (e.g. “Today's Top Hits”); your own playlists and albums work."))
        return 1
    if not save_file.exists():
        emit("error", message=tr("Die Titelliste konnte nicht gelesen werden. Bitte den Link prüfen.",
                                 "The track list could not be read. Please check the link."))
        return 1
    songs = json.loads(save_file.read_text(encoding="utf-8"))
    emit_tracks(songs, save_file)
    return 0


# spotDL can list an artist too, but it looks up every album (a minute for 20)
# and only sees the first ten of each kind. The web player's own query for the
# discography delivers all of them at once.
def discography(artist_id):
    import spotapi

    base = spotapi.Artist().base

    def query(operation, **variables):
        resp = base.client.post(
            "https://api-partner.spotify.com/pathfinder/v1/query", authenticate=True,
            params={
                "operationName": operation,
                "variables": json.dumps({"uri": f"spotify:artist:{artist_id}", **variables}),
                "extensions": json.dumps({"persistedQuery": {
                    "version": 1, "sha256Hash": base.part_hash(operation)}}),
            })
        if resp.fail:
            raise RuntimeError(f"{operation}: {resp.error.string}")
        return resp.response["data"]["artistUnion"]

    name = query("queryArtistOverview", locale="de")["profile"]["name"]
    albums, offset, total = [], 0, 1
    while offset < total:
        page = query("queryArtistDiscographyAll", offset=offset, limit=50,
                     order="DATE_DESC")["discography"]["all"]
        total = page["totalCount"]
        if not page["items"]:
            break
        offset += len(page["items"])
        for item in page["items"]:
            # several releases in one item are editions of the same album
            for a in item["releases"]["items"][:1]:
                covers = (a.get("coverArt") or {}).get("sources") or []
                covers.sort(key=lambda c: c.get("width") or 0)
                fitting = [c for c in covers if (c.get("width") or 0) >= 200] or covers[-1:]
                albums.append({
                    "url": "https://open.spotify.com/album/" + a["id"],
                    "name": a["name"],
                    "type": a.get("type") or "",
                    "year": (a.get("date") or {}).get("year") or 0,
                    "tracks": (a.get("tracks") or {}).get("totalCount") or 0,
                    "cover": fitting[0]["url"] if fitting else "",
                })
    # albums first, then EPs, singles, compilations; each newest first
    order = {"ALBUM": 0, "EP": 1, "SINGLE": 2}
    albums.sort(key=lambda a: order.get(a["type"], 3))
    return name, albums


def cmd_artist(args):
    def give_up():
        emit("error", message=tr("Spotify antwortet nicht. Bitte später noch einmal versuchen.",
                                 "Spotify does not respond. Please try again later."))
        os._exit(1)

    timer = threading.Timer(ARTIST_TIMEOUT, give_up)
    timer.daemon = True
    timer.start()
    m = re.search(r"artist[/:]([A-Za-z0-9]{22})", args.url)
    try:
        if not m:
            raise ValueError("no artist id")
        name, albums = discography(m.group(1))
    except Exception as e:
        timer.cancel()
        emit("log", line=f"{type(e).__name__}: {e}")
        emit("error", message=tr("Die Alben konnten nicht gelesen werden. Album-Links gehen weiterhin.",
                                 "The albums could not be read. Album links still work."))
        return 1
    timer.cancel()
    emit("albums", artist=name, albums=albums)
    return 0


def emit_tracks(songs, save_file):
    tracks = [{
        "name": s["name"],
        "artists": s["artists"],
        "album": s.get("album_name") or "",
        "number": s.get("track_number") or 0,
        "duration": s.get("duration") or 0,
        "url": s["url"],
        "cover": s.get("cover_url") or "",
        "artistId": s.get("artist_id") or "",
    } for s in songs]
    emit("tracks", tracks=tracks, saveFile=str(save_file))


def cmd_status(args):
    """Track list of the last job and which tracks are already there."""
    if not Path(args.save_file).exists():
        return 0
    songs = load_songs(args.save_file)
    emit_tracks(songs, args.save_file)
    report(songs, Path(args.dir), args.format)
    return 0


# --- present files -----------------------------------------------------------

def present_track_ids(folder, fmt):
    import mutagen

    found = {}
    if not folder.exists():
        return found
    for f in folder.rglob("*"):
        # only files of the chosen format count: switching to another
        # format downloads the tracks again
        if f.suffix.lower() != "." + fmt:
            continue
        try:
            audio = mutagen.File(f)
        except Exception:
            continue
        if audio is None or audio.tags is None:
            continue
        for key, value in audio.tags.items():
            values = value if isinstance(value, list) else [value]
            for v in values:
                text = getattr(v, "url", None) or (v.decode("utf-8", "replace")
                                                   if isinstance(v, bytes) else str(v))
                tid = track_id(text) if "spotify" in text else None
                if tid:
                    found[tid] = f
    return found


def report(songs, folder, fmt):
    present = present_track_ids(folder, fmt)
    for s in songs:
        f = present.get(track_id(s["url"]))
        emit("state", url=s["url"], state="ok" if f else "missing",
             file=str(f) if f else "")
    return present


# --- YouTube fallback ----------------------------------------------------------

def youtube_candidates(song, deno):
    artists = song["artists"]
    queries = [f"{' '.join(artists)} {song['name']}"]
    if len(artists) > 1:
        queries.append(f"{artists[0]} {song['name']}")
    seen, results = set(), []
    for q in queries:
        cmd = [sys.executable, "-m", "yt_dlp", "--encoding", "utf-8", "--flat-playlist",
               "--print", "%(id)s\t%(title)s\t%(channel)s\t%(duration)s",
               f"ytsearch10:{q}"]
        cmd[3:3] = ytdlp_args(deno)
        try:
            out = subprocess.run(cmd, env=ENV, capture_output=True, encoding="utf-8",
                                 errors="replace", timeout=SEARCH_TIMEOUT).stdout
        except subprocess.TimeoutExpired:
            emit("log", line=tr("YouTube-Suche antwortet nicht: ", "YouTube search does not respond: ") + q)
            continue
        for line in out.splitlines():
            parts = line.split("\t")
            if len(parts) != 4 or parts[0] in seen:
                continue
            seen.add(parts[0])
            try:
                dur = float(parts[3])
            except ValueError:
                continue
            results.append({"id": parts[0], "title": parts[1],
                            "channel": parts[2], "duration": dur})
    return results


def score(song, cand):
    """Return a score, or None if the candidate does not fit."""
    diff = abs(cand["duration"] - song["duration"])
    name, title = norm(song["name"]), norm(cand["title"])
    if diff > MAX_DURATION_DIFF or name not in title:
        return None
    s = -diff
    channel = norm(cand["channel"])
    if channel.endswith(" topic"):
        s += 10
    if title == name:
        s += 5
    if any(norm(a) in channel for a in song["artists"]):
        s += 3
    return s


def download_pair(youtube_id, song, args):
    query = f"https://music.youtube.com/watch?v={youtube_id}|{song['url']}"
    cmd = [str(SPOTDL), *spotdl_options(args), "download", query]
    run_logged(cmd, cwd=args.dir)


def fallback(song, args):
    cands = youtube_candidates(song, args.deno)
    good = sorted(((score(song, c), c) for c in cands if score(song, c) is not None),
                  key=lambda x: x[0], reverse=True)
    if not good:
        emit("log", line=tr("Kein passendes YouTube-Ergebnis für ", "No matching YouTube result for ")
             + display_name(song))
        return
    best = good[0][1]
    emit("log", line=tr("Ersatz", "Replacement") + f": {best['title']} | {best['channel']} | {best['duration']:.0f} s")
    download_pair(best["id"], song, args)


# --- commands --------------------------------------------------------------------

def load_songs(save_file):
    return json.loads(Path(save_file).read_text(encoding="utf-8"))


def cmd_download(args):
    folder = Path(args.dir)
    folder.mkdir(parents=True, exist_ok=True)
    songs = load_songs(args.save_file)
    if args.only:
        songs = [s for s in songs if s["url"] in args.only]

    present = report(songs, folder, args.format)
    todo = [s for s in songs if track_id(s["url"]) not in present]
    if todo:
        by_name = {display_name(s): s["url"] for s in todo}
        for s in todo:
            emit("state", url=s["url"], state="busy", file="")

        stages = {
            "Searching for song": tr("Suche", "Searching"),
            "Getting audio meta": tr("Suche", "Searching"),
            "Downloading": tr("Lädt", "Downloading"),
            "Converting": tr("Wandelt um", "Converting"),
            "Embedding metadata": tr("Schreibt Tags", "Writing tags"),
        }

        def on_line(line):
            m = re.match(r"^(.+?): (" + "|".join(stages) + r")$", line)
            if m and m.group(1) in by_name:
                emit("stage", url=by_name[m.group(1)], stage=stages[m.group(2)])
                return
            m = re.match(r'^Downloaded "(.+?)":', line) or \
                re.match(r'^Skipping (.+?) \(file already exists\)', line)
            if m and m.group(1) in by_name:
                emit("state", url=by_name[m.group(1)], state="ok", file="")

        # The save file keeps spotDL from asking Spotify again.
        sub = Path(args.save_file).with_suffix(".todo.spotdl")
        sub.write_text(json.dumps(todo, ensure_ascii=False), encoding="utf-8")
        cmd = [str(SPOTDL), *spotdl_options(args),
               "--audio", "youtube-music", "youtube", "--threads", "2",
               "download", str(sub)]
        run_logged(cmd, cwd=args.dir, on_line=on_line)
        sub.unlink(missing_ok=True)

        present = present_track_ids(folder, args.format)
        for s in todo:
            if track_id(s["url"]) not in present:
                emit("state", url=s["url"], state="busy", file="")
                fallback(s, args)

    report(songs, folder, args.format)
    emit("finished")
    return 0


def cmd_candidates(args):
    song = next(s for s in load_songs(args.save_file) if s["url"] == args.url)
    cands = youtube_candidates(song, args.deno)
    for c in cands:
        c["fits"] = score(song, c) is not None
        c["diff"] = round(c["duration"] - song["duration"])
    cands.sort(key=lambda c: abs(c["duration"] - song["duration"]))
    emit("candidates", url=args.url, candidates=cands)
    return 0


def cmd_pick(args):
    song = next(s for s in load_songs(args.save_file) if s["url"] == args.url)
    emit("state", url=song["url"], state="busy", file="")
    download_pair(args.youtube_id, song, args)
    report([song], Path(args.dir), args.format)
    emit("finished")
    return 0


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="command", required=True)

    p = sub.add_parser("list")
    p.add_argument("--save-file", required=True)
    p.add_argument("urls", nargs="+")
    p.set_defaults(func=cmd_list)

    p = sub.add_parser("artist")
    p.add_argument("url")
    p.set_defaults(func=cmd_artist)

    def download_args(p):
        p.add_argument("--save-file", required=True)
        p.add_argument("--dir", required=True)
        p.add_argument("--output", default="{album}/{track-number} - {title}.{output-ext}")
        p.add_argument("--format", default="opus")
        p.add_argument("--deno", default="")
        p.add_argument("--ffmpeg", default="/usr/bin/ffmpeg")

    p = sub.add_parser("status")
    p.add_argument("--save-file", required=True)
    p.add_argument("--dir", required=True)
    p.add_argument("--format", default="opus")
    p.set_defaults(func=cmd_status)

    p = sub.add_parser("download")
    download_args(p)
    p.add_argument("--only", nargs="*", default=[])
    p.set_defaults(func=cmd_download)

    p = sub.add_parser("candidates")
    p.add_argument("--save-file", required=True)
    p.add_argument("--url", required=True)
    p.add_argument("--deno", default="")
    p.set_defaults(func=cmd_candidates)

    p = sub.add_parser("pick")
    download_args(p)
    p.add_argument("--url", required=True)
    p.add_argument("--youtube-id", required=True)
    p.set_defaults(func=cmd_pick)

    args = ap.parse_args()
    try:
        return args.func(args)
    except Exception as e:  # report instead of a silent traceback
        emit("error", message=f"{type(e).__name__}: {e}")
        return 1


if __name__ == "__main__":
    sys.exit(main())
