# Social Extractor — Build Plan

> **Historical.** This was the original plan. The app has since changed: downloads are saved as files in a folder you choose (not to Photos), the home screen is a library grid, and the app is named SociaSava. See [README.md](README.md) for the current design.

An iPhone app that downloads videos and images from Instagram, Facebook, X and TikTok. You share or paste a link, and the media is saved to Photos.

**No server.** Everything runs on the phone.

## Assumptions

- **Personal use.** The app goes on your own iPhone through Xcode, not the App Store (Apple generally rejects media downloaders under guideline 5.2.3). That also lets the app update its own download engine, which the App Store wouldn't allow.
- Only download content you have the right to save.

## How it works on the phone

```
 Link (paste / Share sheet)
        │
        ▼
 ┌───────────────────────── iPhone app ─────────────────────────┐
 │  1. Resolve   embedded Python + yt-dlp / gallery-dl          │
 │               → direct media URLs + required headers         │
 │  2. Download  URLSession (background, progress, resumable)   │
 │  3. Fix up    AVFoundation merges split video+audio;         │
 │               ImageIO converts WebP/AVIF → JPEG              │
 │  4. Save      Photos library                                 │
 └──────────────────────────────────────────────────────────────┘
```

**Why embed yt-dlp instead of writing the extractors in Swift:** these four platforms change their internals constantly. yt-dlp's maintainers keep up with those changes, and a hand-written Swift version would break within weeks. Python is used **only to find the media links**. Swift does the actual downloading, so downloads get native progress and can continue in the background.

**Logged-in content:** an in-app *Accounts* screen opens the real Instagram/Facebook/X login page in a web view. The app keeps the cookies and passes them to yt-dlp, so you never type a password into the app's own code.

**Keeping it working:** a *Check for updates* button in Settings downloads the latest yt-dlp release into the app's storage, so a site change doesn't require reinstalling the app.

## Tech stack

| Part | Choice |
|---|---|
| App | Swift 6, SwiftUI, iOS 17+ |
| Project generation | XcodeGen (`project.yml`), so the project file stays readable and isn't hand-edited |
| Python runtime | CPython 3.13 for iOS (BeeWare *Python-Apple-support* XCFramework), plus a small C bridge |
| Link resolving | yt-dlp (video), gallery-dl (photo posts / carousels), both pure Python |
| Downloading | `URLSession` background session |
| Media fix-up | AVFoundation (`AVMutableComposition`, passthrough export), ImageIO |
| Login cookies | `WKWebView` + `WKHTTPCookieStore` → Netscape `cookies.txt` |

Expected app size is roughly **40–50 MB**, mostly the Python runtime. The UI itself stays lightweight: no third-party Swift packages.

## UI/UX direction

The goal is for the app to feel like something Apple shipped: quiet, fast and obvious. It should not look like a generated "AI app".

**Rules**
- **Native first.** Use SwiftUI system components: `NavigationStack`, `List`, `.sheet`, `ProgressView`, `ShareLink`, `PasteButton`. No custom tab bars, no web views (except the login screen), no UI libraries.
- **Typography does the work.** Use SF Pro with Dynamic Type sizes (`.largeTitle`, `.body`, `.footnote`) and a clear hierarchy. Avoid more than two weights per screen.
- **One accent color.** Neutral system backgrounds (`.systemBackground`, `.secondarySystemBackground`) plus a single restrained accent (deep ink blue or near-black). No gradients, glows, glassy cards, purple-to-pink, or emoji.
- **Icons:** SF Symbols only, used sparingly. No sparkles, no magic wands, no "✨ Powered by".
- **Light mode is the reference design**, with full dark mode support coming free from system colors.
- **Light to run:** instant launch, no onboarding carousel. The first screen is the paste field.
- **Copy is short and human:** "Saved to Photos", not "🎉 Your media has been successfully downloaded!"
- **Motion is subtle:** system spring animations, a light haptic (`.sensoryFeedback(.success)`) on save, and nothing bouncy.
- **Accessible:** VoiceOver labels, Dynamic Type up to accessibility sizes, 44pt tap targets, contrast checked.

**Screens**
1. **Home:** large title, one paste field with a `PasteButton`, and a single primary Download button. Below it, the current download as a slim row with a thumbnail, platform name, and a thin progress bar. Nothing else on screen.
2. **Result sheet:** for carousels, a grid of thumbnails with tap-to-select and a "Save 3 items" button. Single items skip this sheet and save directly.
3. **History:** plain inset `List` with thumbnail, title, platform and time. Swipe to delete; tap to re-share. An empty state of one line of text plus one symbol.
4. **Settings:** standard `Form` with **Accounts** (sign in to Instagram / Facebook / X; shows signed-in state, plus sign-out), **Download engine** (current yt-dlp version + *Check for updates*), and **Storage** (clear cache).
5. **Share Extension:** a compact sheet with a thumbnail, a "Saving…" label, and a checkmark, which closes itself after about 1s.

**Reference apps for tone:** Apple Notes, Things 3, Halide, Overcast settings.

**Process:** sketch each screen in a SwiftUI `#Preview` (light, dark, largest Dynamic Type) before wiring it up, and review each screen against these rules before calling it done.

## Repo layout

```
social-extractor/
├── PLAN.md
├── project.yml                 # XcodeGen spec → SocialExtractor.xcodeproj
├── scripts/
│   └── bootstrap.sh            # fetches Python.xcframework, yt-dlp, gallery-dl into Vendor/
├── Vendor/                     # downloaded by bootstrap.sh (not committed)
├── Shared/                     # code used by both app and Share Extension
│   ├── Extraction/
│   │   ├── PythonRuntime.swift # starts the interpreter, sets sys.path
│   │   ├── PythonBridge.c/.h   # JSON in → JSON out call into Python
│   │   ├── Resolver.swift      # Swift API: resolve(url) async throws -> MediaPost
│   │   └── resolver.py         # wraps yt-dlp / gallery-dl, returns JSON
│   ├── Download/
│   │   ├── Downloader.swift    # URLSession background downloads
│   │   ├── MediaFixer.swift    # AVFoundation merge, image conversion
│   │   └── PhotoSaver.swift
│   ├── Accounts/CookieJar.swift
│   └── Models/
├── SocialExtractor/            # main app target
│   ├── App/
│   └── Views/                  # Home, ResultSheet, History, Settings, Accounts
└── ShareExtension/
```

## What the Python side returns

`resolver.py` has one entry point, `resolve(url, cookies_path) -> JSON`:

```json
{
  "platform": "instagram",
  "title": "Post by @someone",
  "thumbnail": "https://…",
  "items": [
    {
      "type": "video",
      "video_url": "https://…", "audio_url": null,
      "ext": "mp4", "headers": { "User-Agent": "…", "Referer": "…" }
    },
    { "type": "image", "url": "https://…", "ext": "jpg", "headers": {} }
  ]
}
```

- It prefers a single MP4 that already includes audio. If the platform only offers separate video and audio streams (common on Facebook), it returns both URLs, and the app merges them with AVFoundation.
- If yt-dlp finds no video, it falls back to gallery-dl for photo posts.
- Errors come back as `{ "error": { "code": "login_required", "message": "…" } }`, with codes `invalid_url`, `unsupported`, `login_required`, `private`, `not_found`, `rate_limited`, `failed`.

## Phases

### Phase 0 — Setup (½ day)
- Install **Xcode** from the App Store, then `brew install xcodegen`.
- `scripts/bootstrap.sh` downloads the Python runtime, yt-dlp and gallery-dl.
- Generate the project and run a "hello from Python" check in the Simulator.
- **Done when:** the app prints yt-dlp's version on screen in the Simulator.

### Phase 1 — Resolving links (1–2 days)
- `resolver.py`, the C bridge, and `Resolver.swift`.
- Collect 2–3 test links per platform: single video, image post, carousel, and one login-only post. Resolve each one in the Simulator.
- **Done when:** every public test link returns correct media URLs.

### Phase 2 — Download and save (1–2 days)
- `Downloader` with progress, `MediaFixer` (merging and conversion), and `PhotoSaver`.
- **Done when:** each test link ends up in Photos and plays correctly.

### Phase 3 — App UI (2–3 days)
- Home, Result sheet, History, Settings, built in `#Preview` first (light, dark, large text) following the UI/UX rules.
- **Done when:** the whole flow works by tapping, and every screen passes the UI/UX rules.

### Phase 4 — Share Extension (1–2 days)
- Add the "Share → Social Extractor" target so you can share straight from the IG, TikTok, X and FB apps.
- Share code and cookies with the main app through an App Group.
- iOS gives extensions about 120 MB of memory, so the extension only resolves the link and starts a background download. If memory is too tight, it queues the link for the main app instead.
- **Done when:** sharing from the Instagram app saves the media without opening Social Extractor.

### Phase 5 — Accounts and updates (1–2 days)
- Accounts screen: log in through a web view, export cookies to `cookies.txt`, sign out.
- *Check for updates*: fetch the latest yt-dlp release, then load it before the bundled copy.
- Detect a copied link when the app opens and offer to download it.

### Phase 6 — On your phone (½ day)
- Install on the iPhone from Xcode. With a free Apple ID, re-install every 7 days; with a $99/yr account, installs last a year.

**Rough total: 8–12 days of part-time work.**

## Risks and mitigations

| Risk | Mitigation |
|---|---|
| Platforms change and break downloads | In-app yt-dlp update; no reinstall needed |
| Instagram/Facebook require login for many posts | In-app login on the real site; cookies stay on the phone |
| Platforms flag the account you sign in with | Moderate usage; use a secondary account if needed |
| Share Extension memory limit | Resolve only, download in the background; fall back to queueing for the main app |
| Downloads interrupted when the app is closed | Background `URLSession` |
| Photos rejects some formats | Prefer MP4/H.264; convert images with ImageIO |
| Free Apple ID installs expire after 7 days | Re-run from Xcode, or upgrade to the paid account |
