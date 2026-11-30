"""Offline tests for resolver.py. Run: .venv/bin/python -m pytest Shared/Extraction"""

import json

import pytest

import resolver


@pytest.mark.parametrize("url, platform", [
    ("https://www.instagram.com/reel/Chunk8-jurw/", "instagram"),
    ("https://instagram.com/p/abc/", "instagram"),
    ("https://www.facebook.com/watch/?v=1", "facebook"),
    ("https://m.facebook.com/story.php?story_fbid=1", "facebook"),
    ("https://fb.watch/abc/", "facebook"),
    ("https://x.com/a/status/1", "x"),
    ("https://mobile.twitter.com/a/status/1", "x"),
    ("https://vm.tiktok.com/ZMabc/", "tiktok"),
    ("  https://www.tiktok.com/@a/video/1  ", "tiktok"),
])
def test_detect_platform(url, platform):
    assert resolver.detect_platform(url) == platform


@pytest.mark.parametrize("url, code", [
    ("https://youtube.com/watch?v=1", "unsupported"),
    ("https://notinstagram.com/p/1", "unsupported"),
    ("instagram.com/p/1", "invalid_url"),
    ("hello", "invalid_url"),
])
def test_detect_platform_rejects(url, code):
    with pytest.raises(resolver.ResolveError) as err:
        resolver.detect_platform(url)
    assert err.value.code == code


@pytest.mark.parametrize("message, code", [
    ("ERROR: [twitter] 1: No video could be found in this tweet", "no_video"),
    ("ERROR: [facebook] 1: No video found. ... use --cookies-from-browser or --cookies", "login_required"),
    ("ERROR: [Instagram] x: Requested content is not available, rate-limit reached or login required", "login_required"),
    ("ERROR: [TikTok] 1: Your IP address is blocked from accessing this post", "blocked"),
    ("HTTP Error 429: Too Many Requests", "rate_limited"),
    ("HTTP Error 404: Not Found", "not_found"),
    ("something odd", "failed"),
])
def test_classify(message, code):
    assert resolver._classify(message).code == code


def test_resolve_json_never_raises(monkeypatch):
    monkeypatch.setattr(resolver, "resolve", lambda *a: 1 / 0)
    out = json.loads(resolver.resolve_json("https://x.com/a/status/1"))
    assert out["error"]["code"] == "failed"


def test_title_prefers_uploader_over_generic():
    assert resolver._title_from_info({"title": "Video by nasa", "uploader": "nasa"}) == "Post by nasa"
    assert resolver._title_from_info({"title": "TikTok video #123", "uploader": "me"}) == "Post by me"
    assert resolver._title_from_info({"title": "Sunset", "uploader": "me"}) == "Sunset"


# stream picking ---------------------------------------------------------------


def fmt(fid, vcodec, acodec, height=None, protocol="https", ext="mp4", tbr=None, abr=None):
    return {"format_id": fid, "url": f"https://cdn/{fid}", "vcodec": vcodec, "acodec": acodec,
            "height": height, "protocol": protocol, "ext": ext, "tbr": tbr, "abr": abr}


def ids(picked):
    video, audio = picked
    return video["format_id"], audio["format_id"] if audio else None


def test_x_prefers_plain_mp4_over_hls():
    formats = [
        fmt("hls-audio", "none", None, protocol="m3u8_native"),
        fmt("hls-1296", "avc1.4D401F", "none", 720, protocol="m3u8_native"),
        fmt("http-832", None, None, 360),
        fmt("http-2176", None, None, 720),
    ]
    assert ids(resolver.pick_streams(formats)) == ("http-2176", None)


def test_av1_and_vp9_are_never_picked():
    formats = [
        fmt("av1-1080", "av01.0.08M.08", "none", 1080),
        fmt("vp9-1080", "vp09.00.40.08", "none", 1080),
        fmt("h264-720", "avc1.64001F", "none", 720),
        fmt("audio", "none", "mp4a.40.2", ext="m4a", abr=128),
    ]
    assert ids(resolver.pick_streams(formats)) == ("h264-720", "audio")


def test_split_streams_win_when_sharper_than_combined():
    formats = [
        fmt("sd", "avc1", "mp4a", 360),
        fmt("hd-video", "avc1", "none", 1080),
        fmt("audio-lo", "none", "mp4a", ext="m4a", abr=48),
        fmt("audio-hi", "none", "mp4a", ext="m4a", abr=128),
    ]
    assert ids(resolver.pick_streams(formats)) == ("hd-video", "audio-hi")


def test_combined_wins_at_same_resolution():
    formats = [fmt("both", "avc1", "mp4a", 720), fmt("video", "avc1", "none", 720),
               fmt("audio", "none", "mp4a", ext="m4a")]
    assert ids(resolver.pick_streams(formats)) == ("both", None)


def test_silent_video_is_returned_alone():
    formats = [fmt("0", None, "none"), fmt("dash-v", "avc1.64001F", "none", 1280)]
    assert ids(resolver.pick_streams(formats)) == ("dash-v", None)


def test_opus_audio_is_skipped():
    formats = [fmt("video", "avc1", "none", 720), fmt("opus", "none", "opus", ext="webm", abr=160),
               fmt("aac", "none", "mp4a.40.5", ext="m4a", abr=64)]
    assert ids(resolver.pick_streams(formats)) == ("video", "aac")


def test_only_unplayable_video_is_a_clear_error():
    with pytest.raises(resolver.ResolveError) as err:
        resolver.pick_streams([fmt("av1", "av01", "mp4a", 1080), fmt("hls", "avc1", "mp4a", 720, protocol="m3u8")])
    assert err.value.code == "unplayable"
