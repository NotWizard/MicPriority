#!/bin/bash
# Build the signed app and create the local ZIP consumed by the in-app updater.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build.sh release
cd dist
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' MicPriority.app/Contents/Info.plist)
asset="MicPriority-$version-macOS-apple-silicon.zip"
stage=$(mktemp -d .package.XXXXXX)
trap 'rm -rf "$stage"' EXIT
/usr/bin/ditto -c -k --norsrc --keepParent MicPriority.app "$stage/$asset"
/usr/bin/ditto -x -k "$stage/$asset" "$stage/check"
/usr/bin/codesign --verify --deep --strict "$stage/check/MicPriority.app"
/usr/bin/lipo "$stage/check/MicPriority.app/Contents/MacOS/MicPriority" -verify_arch arm64
(cd "$stage" && shasum -a 256 "$asset" > "$asset.sha256")
mv -f "$stage/$asset" "$stage/$asset.sha256" .
echo "$PWD/$asset"
