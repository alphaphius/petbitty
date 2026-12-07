#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -d dist/Petbitty.app ]] || bash scripts/build-app.sh
staging="$(mktemp -d "${TMPDIR:-/tmp}/petbitty-dmg.XXXXXX")"
trap 'rmdir "$staging" 2>/dev/null || true' EXIT
source_app="$(cd dist/Petbitty.app && pwd -P)"
ditto "$source_app" "$staging/Petbitty.app"
codesign --verify --deep --strict "$staging/Petbitty.app"
ln -s /Applications "$staging/Applications"
version="$(plutil -extract CFBundleShortVersionString raw "$source_app/Contents/Info.plist")"
artifact_name="Petbitty-$version-$(uname -m).dmg"
# Finish and verify outside iCloud Documents. A file provider can lock a
# partially written image and prevent macOS from mounting it for verification.
cached_image="$(dirname "$source_app")/$artifact_name"
hdiutil create -volname Petbitty -srcfolder "$staging" -ov -format UDZO "$cached_image"
hdiutil verify "$cached_image"
cp "$cached_image" "dist/$artifact_name"
pending_image="$(mktemp "$PWD/dist/.Petbitty.dmg.XXXXXX")"
cp "$cached_image" "$pending_image"
chmod 644 "$pending_image"
mv -f "$pending_image" dist/Petbitty.dmg
# Only the explicitly created temporary staging folder is removed.
rm -r "$staging/Petbitty.app"
unlink "$staging/Applications"
printf 'Packaged %s/dist/%s\n' "$PWD" "$artifact_name"
