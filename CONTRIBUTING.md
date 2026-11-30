# Contributing to SociaSava

Thanks for helping out. Bug reports, broken links, fixes, features and design polish are all welcome.

## Reporting a problem

[Open an issue](https://github.com/bhimbho/SociaSava/issues) and include:

- **The platform** (Instagram, Facebook, X or TikTok) and the type of post: video, photo, carousel or reel.
- **A public link** that reproduces it, if you can share one. Never post links to private content.
- **What happened:** the exact error text, or what looked wrong (for example "sound but no picture").
- **Your iPhone model, iOS version, and the yt-dlp version** shown in Settings → Download Engine.

Downloads often break because a site changed something. Before reporting, try **Settings → Check for Updates**, restart the app, and test again.

## Setting up

Follow [Install on your iPhone](README.md#install-on-your-iphone) in the README. In short:

```sh
scripts/bootstrap.sh
open SocialExtractor.xcodeproj
```

Put your own team ID and bundle identifier in `Config/Signing.local.xcconfig`, which bootstrap creates for you. Git ignores that file, so your signing details never end up in a pull request.

## Making a change

1. Fork the repo and create a branch from `main`, e.g. `fix/x-photo-posts` or `feature/share-extension`.
2. Make your change and keep it focused. One fix or feature per pull request is easiest to review.
3. Run the checks:
   ```sh
   .venv/bin/python -m pytest Python/tests
   xcodebuild -project SocialExtractor.xcodeproj -scheme SocialExtractor \
     -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build
   ```
4. Open a pull request that says what changed and why, and how you tested it (devices, links, light and dark mode). Add screenshots for UI changes.

## Guidelines

**Code**
- Match the style of the surrounding code: naming, comment density and structure.
- Swift: SwiftUI with Observation (`@Observable`), no third-party Swift packages, iOS 17 minimum.
- Python: the resolver must stay pure Python and depend only on the packages in `scripts/bootstrap.sh`, because compiled modules need an iOS build.
- Add a resolver test for any new stream-selection or error-handling logic. Tests must run offline.
- Run `xcodegen generate` after adding or removing files. Don't commit the generated `.xcodeproj`.

**Design**
- Use native system components (`NavigationStack`, `List`, `Form`, `.sheet`, `ShareLink`) and SF Symbols only.
- Use the palette in `SocialExtractor/Views/Palette.swift` and the terracotta `AccentColor`, not hard-coded colors.
- Keep it quiet: no gradients, emoji or decorative animation. Text should be short and plain, e.g. "Saved", not "🎉 Success!".
- Check light mode, dark mode and the largest Dynamic Type size, and add VoiceOver labels to icon-only buttons.

**Scope**
- SociaSava saves media that's publicly viewable or that you can see while signed in. Contributions that bypass DRM, paywalls or privacy settings won't be accepted.
- Login cookies must never leave the device.

## License

By contributing, you agree that your contributions are licensed under the [MIT License](LICENSE).
