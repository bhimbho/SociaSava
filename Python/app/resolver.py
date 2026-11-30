"""Turn a social media link into direct media URLs.

This runs inside the app's embedded Python. It never downloads media itself:
Swift downloads the returned URLs with URLSession, using the returned headers.

Entry points for Swift (all return JSON strings):
  resolve_json(url, cookies_path)
  engine_info_json()
  update_ytdlp_json(dest_dir)
Run directly to test a link:  python resolver.py <url> [cookies.txt]
"""

from __future__ import annotations

import json
import os
import sys
import urllib.request
from urllib.parse import urlparse

try:  # iOS has no system CA file that OpenSSL can read
    import certifi

    os.environ.setdefault("SSL_CERT_FILE", certifi.where())
except ImportError:
    pass

import yt_dlp

PLATFORM_HOSTS = {
    "instagram": ("instagram.com", "instagr.am"),
    "facebook": ("facebook.com", "fb.watch", "fb.com"),
    "x": ("x.com", "twitter.com"),
    "tiktok": ("tiktok.com",),
}

DEFAULT_TITLES = {
    "instagram": "Instagram post",
    "facebook": "Facebook post",
    "x": "X post",
    "tiktok": "TikTok video",
}

# What iPhones can decode. VP9 and AV1 play as sound with a blank picture (or not at all),
# and playlists (HLS/DASH manifests) download as text, so they're never picked.
PLAYABLE_VIDEO_CODECS = ("avc", "h264", "hvc", "hev", "h265")
PLAYABLE_AUDIO_CODECS = ("mp4a", "aac")
VIDEO_CONTAINERS = {"mp4", "mov", "m4v"}
AUDIO_CONTAINERS = {"m4a", "mp4"}
DIRECT_PROTOCOLS = {"http", "https"}

IMAGE_EXTS = {"jpg", "jpeg", "png", "webp", "heic", "avif", "gif"}


class ResolveError(Exception):
    """A failure shown to the user. `code` is stable; `message` is human text."""

    def __init__(self, code: str, message: str):
        super().__init__(message)
        self.code = code
        self.message = message


def detect_platform(url: str) -> str:
    parsed = urlparse(url.strip())
    if parsed.scheme not in ("http", "https") or not parsed.hostname:
        raise ResolveError("invalid_url", "That doesn't look like a link.")
    host = parsed.hostname.lower()
    for platform, hosts in PLATFORM_HOSTS.items():
        if any(host == h or host.endswith("." + h) for h in hosts):
            return platform
    raise ResolveError("unsupported", "Only Instagram, Facebook, X and TikTok links are supported.")


def resolve(url: str, cookies_path: str | None = None) -> dict:
    url = url.strip()
    platform = detect_platform(url)
    try:
        post = _resolve_ytdlp(url, cookies_path)
    except ResolveError as err:
        if err.code != "no_video":
            raise
        # gallery-dl can't read X without a login; the public embed endpoint can.
        post = _resolve_x_photos(url) if platform == "x" else _resolve_gallery_dl(url, cookies_path)
    if not post["items"]:
        raise ResolveError("no_media", "No downloadable media found in that post.")
    post["platform"] = platform
    post["title"] = post.get("title") or DEFAULT_TITLES[platform]
    return post


def resolve_json(url: str, cookies_path: str | None = None) -> str:
    try:
        return json.dumps(resolve(url, cookies_path or None))
    except ResolveError as err:
        return json.dumps({"error": {"code": err.code, "message": err.message}})
    except Exception as err:  # never let a Python exception cross into Swift
        return json.dumps({"error": {"code": "failed", "message": f"Couldn't read this link. ({type(err).__name__})"}})


# yt-dlp ---------------------------------------------------------------------


def _resolve_ytdlp(url: str, cookies_path: str | None) -> dict:
    opts = {
        # Streams are chosen by pick_streams(); this only keeps yt-dlp from
        # complaining that it can't merge without ffmpeg.
        "format": "best/bestvideo",
        "quiet": True,
        "no_warnings": True,
        "noprogress": True,
        "noplaylist": False,
        "socket_timeout": 20,
        "retries": 2,
        "extract_flat": False,
        "logger": _SilentLogger(),
    }
    if cookies_path:
        opts["cookiefile"] = cookies_path

    try:
        with yt_dlp.YoutubeDL(opts) as ydl:
            info = ydl.extract_info(url, download=False)
            if not info:
                raise ResolveError("no_media", "No downloadable media found in that post.")
            entries = info.get("entries") if info.get("_type") == "playlist" else [info]
            items = [item for e in entries or [] if e for item in _items_from_entry(ydl, e)]
            return {
                "title": _title_from_info(info),
                "thumbnail": info.get("thumbnail") or next((e.get("thumbnail") for e in entries or [] if e), None),
                "items": items,
            }
    except yt_dlp.utils.DownloadError as err:
        raise _classify(str(err)) from err


def _items_from_entry(ydl: yt_dlp.YoutubeDL, entry: dict) -> list[dict]:
    if entry.get("vcodec") == "none" and (entry.get("ext") or "").lower() in IMAGE_EXTS and entry.get("url"):
        return [_image_item(ydl, entry["url"], entry.get("ext"), entry.get("http_headers"))]
    formats = entry.get("formats") or ([entry] if entry.get("url") else [])
    if not formats:
        return []
    video, audio = pick_streams(formats)
    return [_video_item(ydl, entry, video, audio)]


def _codec(fmt: dict, key: str) -> str | None:
    """Lowercased codec, "none" if the stream has no such track, None if unknown."""
    value = (fmt.get(key) or "").lower()
    return None if value in ("", "?") else value


def _has_video(fmt: dict) -> bool:
    return _codec(fmt, "vcodec") != "none"


def _has_audio(fmt: dict) -> bool:
    return _codec(fmt, "acodec") != "none"


def _playable_video(fmt: dict) -> bool:
    codec = _codec(fmt, "vcodec")
    if codec is None:  # unknown: trust the container (X and Instagram leave codecs blank)
        return (fmt.get("ext") or "").lower() in VIDEO_CONTAINERS
    return codec.startswith(PLAYABLE_VIDEO_CODECS)


def _playable_audio(fmt: dict) -> bool:
    codec = _codec(fmt, "acodec")
    if codec is None:
        return (fmt.get("ext") or "").lower() in AUDIO_CONTAINERS
    return codec.startswith(PLAYABLE_AUDIO_CODECS)


def _direct(fmt: dict) -> bool:
    return fmt.get("protocol") in DIRECT_PROTOCOLS and bool(fmt.get("url"))


def _video_rank(fmt: dict) -> tuple:
    codec = _codec(fmt, "vcodec") or ""
    # Resolution first; at equal size H.264 beats HEVC because every app accepts it when shared.
    return (fmt.get("height") or 0, codec.startswith(("avc", "h264")), fmt.get("tbr") or 0)


def pick_streams(formats: list[dict]) -> tuple[dict, dict | None]:
    """Choose a video stream an iPhone can show, plus a separate audio stream if needed.

    Prefers one file with sound; uses split video+audio only when it's sharper or the
    only way to get sound. A video with no audio anywhere is returned on its own.
    """
    direct = [f for f in formats if _direct(f)]
    combined = [f for f in direct if _has_video(f) and _has_audio(f)
                and _playable_video(f) and (_codec(f, "acodec") is None or _playable_audio(f))]
    video_only = [f for f in direct if _has_video(f) and not _has_audio(f) and _playable_video(f)]
    audio_only = [f for f in direct if not _has_video(f) and _has_audio(f) and _playable_audio(f)]

    best_combined = max(combined, key=_video_rank, default=None)
    best_video = max(video_only, key=_video_rank, default=None)
    best_audio = max(audio_only, key=lambda f: (f.get("abr") or f.get("tbr") or 0), default=None)

    if best_video and best_audio and (
        best_combined is None or (best_video.get("height") or 0) > (best_combined.get("height") or 0)
    ):
        return best_video, best_audio
    if best_combined:
        return best_combined, None
    if best_video:
        return best_video, None  # the post genuinely has no sound
    if any(_has_video(f) for f in formats):
        raise ResolveError("unplayable", "This video uses a format iPhone can't play.")
    raise ResolveError("no_video", "No video in this post.")


def _video_item(ydl: yt_dlp.YoutubeDL, entry: dict, video: dict, audio: dict | None) -> dict:
    return {
        "type": "video",
        "video_url": video["url"],
        "video_headers": _headers(ydl, video),
        "audio_url": audio["url"] if audio else None,
        "audio_headers": _headers(ydl, audio) if audio else None,
        "audio_ext": (audio.get("ext") or "m4a") if audio else None,
        "ext": video.get("ext") or "mp4",
        "width": video.get("width"),
        "height": video.get("height"),
        "duration": entry.get("duration"),
        "thumbnail": entry.get("thumbnail"),
    }


def _image_item(ydl: yt_dlp.YoutubeDL | None, url: str, ext: str | None, headers: dict | None) -> dict:
    headers = dict(headers or {})
    if ydl is not None:
        cookie = ydl.cookiejar.get_cookie_header(url)
        if cookie:
            headers["Cookie"] = cookie
    return {"type": "image", "url": url, "headers": headers, "ext": (ext or "jpg").lower()}


def _headers(ydl: yt_dlp.YoutubeDL, fmt: dict) -> dict:
    headers = dict(fmt.get("http_headers") or {})
    # Some CDNs (TikTok) only serve the file to the session that resolved it.
    cookie = ydl.cookiejar.get_cookie_header(fmt["url"])
    if cookie:
        headers["Cookie"] = cookie
    return headers


def _title_from_info(info: dict) -> str | None:
    uploader = info.get("uploader") or info.get("channel") or info.get("uploader_id")
    title = (info.get("title") or "").strip()
    generic = not title or title.lower().startswith(("video by", "post by", "tiktok video #")) or title.isdigit()
    if uploader and generic:
        return f"Post by {uploader}"
    return title[:120] or None


class _SilentLogger:
    def debug(self, msg): pass
    def info(self, msg): pass
    def warning(self, msg): pass
    def error(self, msg): pass


# gallery-dl (photo posts) ---------------------------------------------------


def _resolve_gallery_dl(url: str, cookies_path: str | None) -> dict:
    from gallery_dl import config, job

    config.clear()
    if cookies_path:
        config.set((), "cookies", cookies_path)
    data_job = job.DataJob(url, file=None)
    data_job.run()

    if data_job.exception and not data_job.data_urls:
        raise _classify(f"{type(data_job.exception).__name__}: {data_job.exception}")

    items = []
    title = None
    for media_url, meta in zip(data_job.data_urls, data_job.data_meta):
        ext = (meta.get("extension") or "").lower()
        if ext in IMAGE_EXTS:
            items.append(_image_item(None, media_url, ext, None))
        elif ext in ("mp4", "mov", "m4v"):
            items.append({"type": "video", "video_url": media_url, "video_headers": {},
                          "audio_url": None, "audio_headers": None, "ext": ext})
        if title is None:
            author = meta.get("author")
            owner = meta.get("username") or (author.get("name") if isinstance(author, dict) else None)
            title = f"Post by {owner}" if owner else None
    return {"title": title, "thumbnail": items[0]["url"] if items and items[0]["type"] == "image" else None, "items": items}


# X photo posts --------------------------------------------------------------


def _resolve_x_photos(url: str) -> dict:
    import re

    match = re.search(r"/status(?:es)?/(\d+)", url)
    if not match:
        raise ResolveError("invalid_url", "That doesn't look like a link to a post.")
    api = f"https://cdn.syndication.twimg.com/tweet-result?id={match.group(1)}&token=a&lang=en"
    request = urllib.request.Request(api, headers={"User-Agent": "Mozilla/5.0"})
    try:
        with urllib.request.urlopen(request, timeout=20) as response:
            tweet = json.load(response)
    except Exception as err:
        raise _classify(str(err)) from err
    if tweet.get("__typename") != "Tweet":
        raise ResolveError("not_found", "This post is unavailable or was removed.")

    items = []
    for media in tweet.get("mediaDetails") or []:
        if media.get("type") == "photo" and media.get("media_url_https"):
            base, _, ext = media["media_url_https"].rpartition(".")
            items.append(_image_item(None, f"{base}?format={ext}&name=orig", ext, None))
    owner = (tweet.get("user") or {}).get("screen_name")
    return {"title": f"Post by @{owner}" if owner else None,
            "thumbnail": items[0]["url"] if items else None, "items": items}


# engine info and updates ----------------------------------------------------

YTDLP_RELEASE_API = "https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest"
UPDATE_FILENAME = "yt-dlp.zip"  # the app puts this on sys.path ahead of the bundled copy


def engine_info_json() -> str:
    try:
        from gallery_dl.version import __version__ as gallery_dl_version
    except ImportError:
        gallery_dl_version = None
    return json.dumps({
        "yt_dlp": yt_dlp.version.__version__,
        "gallery_dl": gallery_dl_version,
        "python": sys.version.split()[0],
        "updated": UPDATE_FILENAME in (yt_dlp.__file__ or ""),
    })


def update_ytdlp_json(dest_dir: str) -> str:
    """Download the latest yt-dlp release into dest_dir. It loads on the next app launch."""
    import zipfile

    try:
        request = urllib.request.Request(YTDLP_RELEASE_API, headers={"User-Agent": "SocialExtractor"})
        with urllib.request.urlopen(request, timeout=20) as response:
            release = json.load(response)
        latest = release["tag_name"]
        if latest == yt_dlp.version.__version__:
            return json.dumps({"version": latest, "updated": False})

        asset = next(a for a in release["assets"] if a["name"] == "yt-dlp")
        os.makedirs(dest_dir, exist_ok=True)
        final = os.path.join(dest_dir, UPDATE_FILENAME)
        partial = final + ".part"
        urllib.request.urlretrieve(asset["browser_download_url"], partial)
        with zipfile.ZipFile(partial) as archive:
            if "yt_dlp/__init__.py" not in archive.namelist():
                raise ValueError("release archive has no yt_dlp package")
        os.replace(partial, final)
        return json.dumps({"version": latest, "updated": True})
    except Exception as err:
        return json.dumps({"error": {"code": "update_failed",
                                     "message": f"Couldn't update the download engine. ({type(err).__name__})"}})


# errors ---------------------------------------------------------------------


def _classify(message: str) -> ResolveError:
    text = message.lower()
    if any(s in text for s in ("no video formats", "no video could be found", "there is no video", "no video in this")):
        return ResolveError("no_video", "No video in this post.")
    if any(s in text for s in ("login required", "login_required", "log in", "authorizationerror",
                               "use --cookies", "requested content is not available", "authentication")):
        return ResolveError("login_required", "This post needs you to be signed in. Add the account in Settings.")
    if "ip address is blocked" in text or "not available in your country" in text or "geo restrict" in text:
        return ResolveError("blocked", "This post isn't available from your network or region.")
    if "private" in text:
        return ResolveError("private", "This post is private.")
    if "429" in text or "rate-limit" in text or "rate limit" in text or "too many requests" in text:
        return ResolveError("rate_limited", "Too many requests right now. Try again in a few minutes.")
    if any(s in text for s in ("404", "not found", "unavailable", "removed", "does not exist", "deleted")):
        return ResolveError("not_found", "This post is unavailable or was removed.")
    if any(s in text for s in ("timed out", "timeout", "connection", "network", "name resolution")):
        return ResolveError("network", "Couldn't reach the site. Check your connection.")
    return ResolveError("failed", "Couldn't download this link.")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit("usage: python resolver.py <url> [cookies.txt]")
    out = json.loads(resolve_json(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else None))
    if "error" in out:
        sys.exit(f"[{out['error']['code']}] {out['error']['message']}")
    print(f"{out['platform']}: {out['title']}")
    for i, item in enumerate(out["items"]):
        if item["type"] == "video":
            split = " + separate audio" if item["audio_url"] else ""
            print(f"  {i}: video {item.get('width')}x{item.get('height')} {item['ext']}{split}")
        else:
            print(f"  {i}: image {item['ext']}")
