# SociaSava

An iPhone app that downloads videos and photos from Instagram, Facebook, X and TikTok. Paste a link and the media lands in your library, saved as files in a folder you choose and ready to share to any app.

Everything runs on the phone. There's no server: [yt-dlp](https://github.com/yt-dlp/yt-dlp) and [gallery-dl](https://github.com/mikf/gallery-dl) run inside the app on an embedded Python.

## How it works

1. **Resolve.** `Python/app/resolver.py` turns a link into direct media URLs. It only picks streams an iPhone can play: plain files (no HLS/DASH playlists) with H.264/HEVC video and AAC audio.
2. **Download.** Swift downloads those URLs with `URLSession`, showing progress.
3. **Fix up.** Separate video and audio streams are merged with AVFoundation, and WebP/AVIF images are converted to JPEG.
4. **Save.** Files go to *On My iPhone › SociaSava* (visible in Files) or a folder you pick in Settings.

Signing in to a site (Settings → Accounts) opens its real login page in a web view. The cookies stay on the device and are passed to yt-dlp. **Check for Updates** downloads the latest yt-dlp into the app's storage, so a site change doesn't need a reinstall.

## Project layout

| Path | What it is |
|---|---|
| `Python/app/resolver.py` | Link → media URLs, stream selection, error messages, yt-dlp updater |
| `Python/tests/` | Offline tests for the resolver (`pytest`) |
| `SocialExtractor/Bridge/` | Small C bridge: start Python, call a function, get JSON back |
| `SocialExtractor/Engine/` | Swift wrapper around the interpreter and the resolver's JSON |
| `SocialExtractor/Download/` | Downloads, merging, image conversion, thumbnails |
| `SocialExtractor/Store/` | Library index, save folders, login cookies |
| `SocialExtractor/Views/` | SwiftUI screens: library, link bar, viewer, carousel picker, settings |
| `project.yml` | XcodeGen spec for `SocialExtractor.xcodeproj` |
| `scripts/bootstrap.sh` | Fetches Python for iOS and the Python packages, then generates the project |

## Setup

Requires Xcode, Python 3.13 and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
scripts/bootstrap.sh          # downloads Vendor/ (Python.xcframework, app_packages) and generates the project
open SocialExtractor.xcodeproj
```

Set your own signing team in `project.yml` (`DEVELOPMENT_TEAM`), then run on a device or an Apple silicon Simulator.

Run the resolver tests:

```sh
python3.13 -m venv .venv && .venv/bin/pip install yt-dlp gallery-dl pytest
.venv/bin/python -m pytest Python/tests
```

Try a link from the command line:

```sh
.venv/bin/python Python/app/resolver.py "https://www.tiktok.com/@user/video/123"
```

Debug builds accept launch arguments for testing without tapping: `-autoLink <url>`, `-autoKeepAll YES`, `-openFirst YES` and `-openSettings YES`.

## Notes

- Built for personal use and installed from Xcode. The App Store doesn't allow apps like this.
- Only download content you have the right to save.
