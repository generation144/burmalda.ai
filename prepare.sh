#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p Vendor
if [ ! -d Vendor/llama.xcframework ]; then
  curl -fsSL --retry 4 -o Vendor/llama.zip "https://github.com/ggml-org/llama.cpp/releases/download/b13748/llama-b13748-xcframework.zip"
  echo "d9e0f0101c8612a082f11c8030e228a621ba902171ab0059e3a161e305ec496f  Vendor/llama.zip" | shasum -a 256 -c -
  ditto -x -k Vendor/llama.zip Vendor/
  mv Vendor/build-apple/llama.xcframework Vendor/llama.xcframework
fi
sips -z 1024 1024 App/Assets.xcassets/Portrait.imageset/portrait.png --out App/Assets.xcassets/AppIcon.appiconset/Icon.png
if ! command -v xcodegen >/dev/null; then
  HOMEBREW_NO_AUTO_UPDATE=1 brew install xcodegen
fi
xcodegen generate

