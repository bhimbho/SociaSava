<p align="center"><img src="docs/logo.png" width="128" height="128" alt="SociaSava icon: a speech bubble with a download arrow"></p>

# SociaSava

Save videos and photos from Instagram, Facebook, X and TikTok on your iPhone. Copy a link, tap Paste, and it's in your library, saved as a real file you can keep, find in the Files app, or share to any app.

Everything runs on the phone. There's no server, no account and no tracking.

[![License: MIT](https://img.shields.io/badge/License-MIT-b4502c.svg)](LICENSE)
![Platform: iOS 17+](https://img.shields.io/badge/iOS-17%2B-lightgrey.svg)
![Swift](https://img.shields.io/badge/Swift-SwiftUI-orange.svg)
[![Contributions welcome](https://img.shields.io/badge/contributions-welcome-brightgreen.svg)](CONTRIBUTING.md)

## Features

- **Paste and go.** One tap on Paste reads the copied link and starts the download.
- **Four platforms.** Instagram (posts, reels, carousels), Facebook, X (videos and photos) and TikTok.
- **Files you own.** Downloads are saved to *On My iPhone › SociaSava*, or any folder you pick, including iCloud Drive.
- **A proper library.** A grid grouped by day, a full-screen viewer with swipe between items and swipe down to close, and share to WhatsApp, AirDrop or anywhere else.
- **Carousel picker.** Choose which photos and videos to keep from a multi-item post.
- **Always playable.** Only formats iPhones can play are picked (H.264/HEVC video, AAC audio), and split video and audio streams are merged on the device.
- **Private posts.** Sign in to a site from Settings, on its own login page. Your login stays on the phone.
- **Stays working.** When a site changes, *Check for Updates* pulls the latest download engine, with no reinstall needed.
- **Native and light.** SwiftUI and system components only, light and dark mode, Dynamic Type and VoiceOver.

## How it works

```
Link ─▶ resolver.py (yt-dlp / gallery-dl, embedded Python)
          │  direct media URLs + headers
          ▼
       URLSession download ─▶ AVFoundation merge / image conversion ─▶ your folder + library
```

1. **Resolve.** [`Python/app/resolver.py`](Python/app/resolver.py) runs [yt-dlp](https://github.com/yt-dlp/yt-dlp) and [gallery-dl](https://github.com/mikf/gallery-dl) on CPython embedded in the app, and returns the direct URLs of the best playable streams.
2. **Download.** Swift fetches those URLs with `URLSession` and reports progress.
3. **Fix up.** Separate video and audio are merged without re-encoding, and WebP/AVIF images are converted to JPEG.
4. **Save.** Files are moved into your save folder and added to the library.

## Install on your iPhone

SociaSava isn't on the App Store (Apple doesn't allow apps like it), so you build it with Xcode and install it on your own phone.

**You need:** a Mac with [Xcode](https://apps.apple.com/app/xcode/id497799835), Python 3.13 (`brew install python@3.13`), [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) and a free Apple ID.

```sh
git clone https://github.com/bhimbho/SociaSava.git
cd SociaSava
scripts/bootstrap.sh            # downloads Python for iOS + packages into Vendor/, generates the Xcode project
open SocialExtractor.xcodeproj
```

Then in Xcode:

1. Sign in with your Apple ID: **Xcode → Settings → Accounts**.
2. Open `Config/Signing.local.xcconfig` (bootstrap creates it; git ignores it). Set `DEVELOPMENT_TEAM` to your team ID and `PRODUCT_BUNDLE_IDENTIFIER` to something unique, such as `com.yourname.SociaSava`.
3. Connect your iPhone, turn on **Settings → Privacy & Security → Developer Mode**, select your phone in Xcode and press **Run**.
4. The first time, trust your Apple ID on the phone: **Settings → General → VPN & Device Management**.

With a free Apple ID the app expires after 7 days. Press Run again to renew it. A paid developer account extends this to a year.

## Using it

1. Copy a link in Instagram, Facebook, X or TikTok (Share → Copy Link).
2. Open SociaSava and tap the **Paste** button.
3. For carousels, pick what you want and tap **Download**.
4. Tap anything in the library to view it. Use **Share** to send it to another app, or to save it to Photos.

If a post needs an account, the app asks you to sign in. You can also do this anytime under **Settings → Accounts**.

## Project structure

| Path | What's there |
|---|---|
| [`Python/app/resolver.py`](Python/app/resolver.py) | Link → media URLs, stream selection, user-facing errors, engine updater |
| [`Python/tests/`](Python/tests) | Offline tests for the resolver |
| [`SocialExtractor/Bridge/`](SocialExtractor/Bridge) | C bridge: start Python, call a function, get JSON back |
| [`SocialExtractor/Engine/`](SocialExtractor/Engine) | Swift side of the resolver and engine updates |
| [`SocialExtractor/Download/`](SocialExtractor/Download) | Downloads, merging, playability checks, thumbnails |
| [`SocialExtractor/Store/`](SocialExtractor/Store) | Library index, save folders, login cookies |
| [`SocialExtractor/Views/`](SocialExtractor/Views) | SwiftUI screens and the color palette |
| [`project.yml`](project.yml) | XcodeGen spec (the `.xcodeproj` is generated, not committed) |
| [`Config/`](Config) | Signing defaults; your own team ID goes in the git-ignored `Signing.local.xcconfig` |
| [`scripts/bootstrap.sh`](scripts/bootstrap.sh) | Fetches `Vendor/` and generates the project |

## Development

```sh
# Resolver tests
python3.13 -m venv .venv && .venv/bin/pip install yt-dlp gallery-dl pytest
.venv/bin/python -m pytest Python/tests

# Try a link from the command line
.venv/bin/python Python/app/resolver.py "https://www.tiktok.com/@user/video/123"

# Regenerate the Xcode project after adding or removing files
xcodegen generate
```

Debug builds accept launch arguments, so you can test flows in the Simulator without tapping:

| Argument | Effect |
|---|---|
| `-autoLink <url>` | Starts downloading that link at launch |
| `-autoKeepAll YES` | Keeps every item of a carousel, skipping the picker |
| `-openFirst YES` | Opens the newest item in the viewer |
| `-openSettings YES` | Opens Settings |

```sh
xcrun simctl launch booted <your.bundle.id> -autoLink "https://x.com/user/status/123"
```

## Contributing

Contributions are welcome: bug reports, links that don't work, fixes, features and design polish. See [CONTRIBUTING.md](CONTRIBUTING.md) for setup, guidelines and how to open a pull request.

Good places to start:

- A **Share Extension**, so you can tap Share → SociaSava from inside the Instagram or TikTok app
- **Background downloads** that continue after you leave the app
- **Multi-select** in the library to share or delete several items at once
- More resolver tests using real-world format lists

## Responsible use

SociaSava is for saving content you have the right to keep: your own posts, content shared with permission, or content whose license allows it. Respect creators and each platform's terms of service. Don't re-upload other people's work as your own.

SociaSava isn't affiliated with or endorsed by Meta, X Corp. or TikTok.

## License

SociaSava is released under the [MIT License](LICENSE). It bundles open-source components with their own licenses. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
