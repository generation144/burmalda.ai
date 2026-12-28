#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
bash prepare.sh
xcodebuild -project Burmalda.xcodeproj -scheme Burmalda -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$PWD/Derived" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  COMPILER_INDEX_STORE_ENABLE=NO build
app="Derived/Build/Products/Release-iphoneos/Burmalda.app"
mkdir -p dist/Payload
ditto "$app" dist/Payload/Burmalda.app
cd dist
ditto -c -k --keepParent Payload burmalda.ai.ipa
shasum -a 256 burmalda.ai.ipa

