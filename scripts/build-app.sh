#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
build_root="${PETBITTY_BUILD_DIR:-$HOME/Library/Caches/org.petbitty.build}"
app="$build_root/Petbitty.app"
# Never replace a mapped executable/dylib or its signature while it is running.
# A local rebuild must wait for a normal quit, just like an app update.
while IFS= read -r pid; do
  running_command="$(ps -p "$pid" -o command= 2>/dev/null || true)"
  case "$running_command" in
    "$app/Contents/MacOS/Petbitty"*)
      printf 'Quit Petbitty before rebuilding. The running app has not been changed.\n' >&2
      exit 1
      ;;
  esac
done < <(pgrep -x Petbitty || true)
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" dist .build/local
# Direct compilation also works on Command Line Tools-only Macs.
bash scripts/build-core.sh
xcrun swiftc -swift-version 5 -O -parse-as-library -target "$(uname -m)-apple-macosx14.0" \
  -I .build/local -L .build/local -lPetbittyCore \
  -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  Sources/PetbittyApp/*.swift -o "$app/Contents/MacOS/Petbitty"
mkdir -p "$app/Contents/Frameworks"
cp .build/local/libPetbittyCore.dylib "$app/Contents/Frameworks/"
cp Resources/Info.plist "$app/Contents/Info.plist"
if [[ "${PETBITTY_USE_LOCAL_ARTWORK:-0}" == 1 ]]; then
  character_source="$PWD/Resources/Characters"
else
  character_source="$PWD/.build/local/starter-characters"
  xcrun swift scripts/make-starter-characters.swift "$character_source"
fi
staged_chars="$(mktemp -d "$app/Contents/Resources/.characters.XXXXXX")"
cp -R "$character_source/." "$staged_chars/"
rm -rf "$app/Contents/Resources/Characters"
mv "$staged_chars" "$app/Contents/Resources/Characters"
xcrun swift scripts/make-icon.swift .build/local/Petbitty.iconset
iconutil -c icns .build/local/Petbitty.iconset -o "$app/Contents/Resources/Petbitty.icns"
# Finder/iCloud may attach FinderInfo while the bundle is being assembled.
# Strip only signing-incompatible metadata from this generated artifact.
xattr -dr com.apple.FinderInfo "$app" 2>/dev/null || true
xattr -dr com.apple.ResourceFork "$app" 2>/dev/null || true
codesign --force --sign - "$app/Contents/Frameworks/libPetbittyCore.dylib"
codesign --force --sign - --entitlements Resources/Petbitty.entitlements "$app"
codesign --verify --deep --strict "$app"
# Keep executable bundles out of cloud-synced Documents folders: file-provider
# FinderInfo can invalidate a code signature there. dist exposes a local link.
if [[ -L dist/Petbitty.app ]]; then
  unlink dist/Petbitty.app
elif [[ -d dist/Petbitty.app ]]; then
  mv dist/Petbitty.app "dist/Petbitty-previous-$(date +%s).app"
fi
ln -s "$app" dist/Petbitty.app
printf 'Built %s\n' "$app"
