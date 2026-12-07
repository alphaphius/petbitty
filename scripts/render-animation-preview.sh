#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/build-core.sh
preview_bundle="$PWD/.build/checks/Preview.app/Contents"
mkdir -p "$preview_bundle/MacOS" "$preview_bundle/Resources" .build/previews
cp -R Resources/Characters "$preview_bundle/Resources/"
xcrun swiftc -swift-version 5 -O -parse-as-library -I .build/local -L .build/local -lPetbittyCore \
  -Xlinker -rpath -Xlinker "$PWD/.build/local" \
  Sources/PetbittyApp/DisplayOptions.swift Sources/PetbittyApp/Preferences.swift Sources/PetbittyApp/SpriteStore.swift \
  Sources/PetbittyApp/AtlasAlignment.swift Sources/PetbittyApp/BalloonGeometry.swift \
  Tests/AnimationPreview.swift -o "$preview_bundle/MacOS/Preview"
preview_data="$(mktemp -d "${TMPDIR:-/tmp}/petbitty-preview.XXXXXX")"
trap 'rm -rf "$preview_data"' EXIT
PETBITTY_DATA_DIR="$preview_data" "$preview_bundle/MacOS/Preview" "$PWD/.build/previews" "$@"
