#!/bin/zsh
# Fetch everything the Xcode project needs that isn't committed:
#   Vendor/Python.xcframework  CPython for iOS (BeeWare Python-Apple-support)
#   Vendor/app_packages        yt-dlp, gallery-dl and their pure-Python deps
#   Config/Signing.local.xcconfig  your team ID and bundle identifier (from the .example)
# Then generate SocialExtractor.xcodeproj with XcodeGen.
#
# Usage: scripts/bootstrap.sh [--force]

set -euo pipefail

PYTHON_SUPPORT_TAG="3.13-b18"
PYTHON_SUPPORT_ASSET="Python-3.13-iOS-support.b18.tar.gz"
PACKAGES=(yt-dlp gallery-dl certifi requests urllib3 idna charset-normalizer)

ROOT=${0:A:h:h}
VENDOR="$ROOT/Vendor"
HOST_PYTHON=${HOST_PYTHON:-python3.13}

[[ "${1:-}" == "--force" ]] && rm -rf "$VENDOR"
mkdir -p "$VENDOR"

if [[ ! -d "$VENDOR/Python.xcframework" ]]; then
  echo "→ Downloading Python for iOS ($PYTHON_SUPPORT_TAG)"
  tmp=$(mktemp -d)
  curl -fsSL -o "$tmp/support.tar.gz" \
    "https://github.com/beeware/Python-Apple-support/releases/download/$PYTHON_SUPPORT_TAG/$PYTHON_SUPPORT_ASSET"
  tar -xzf "$tmp/support.tar.gz" -C "$tmp" Python.xcframework
  mv "$tmp/Python.xcframework" "$VENDOR/"
  rm -rf "$tmp"
fi

echo "→ Installing Python packages into Vendor/app_packages"
rm -rf "$VENDOR/app_packages"
# Pure-Python wheels only: anything with compiled code would need an iOS build.
"$HOST_PYTHON" -m pip install --quiet --disable-pip-version-check \
  --target "$VENDOR/app_packages" \
  --only-binary=:all: --platform any --implementation py --python-version 3.13 \
  --no-deps "${PACKAGES[@]}"
# Bytecode and console scripts aren't used in the app bundle.
find "$VENDOR/app_packages" -name "__pycache__" -type d -prune -exec rm -rf {} +
rm -rf "$VENDOR/app_packages/bin" "$VENDOR/app_packages/share"

if [[ ! -f "$ROOT/Config/Signing.local.xcconfig" ]]; then
  cp "$ROOT/Config/Signing.local.xcconfig.example" "$ROOT/Config/Signing.local.xcconfig"
  echo "→ Created Config/Signing.local.xcconfig: add your team ID and bundle identifier there"
fi

if command -v xcodegen >/dev/null; then
  echo "→ Generating Xcode project"
  (cd "$ROOT" && xcodegen generate --quiet)
else
  echo "! xcodegen not found (brew install xcodegen); skipping project generation"
fi

echo "✓ Done"
