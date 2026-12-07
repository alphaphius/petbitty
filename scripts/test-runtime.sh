#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/build-core.sh
test_bundle="$PWD/.build/checks/RuntimeChecks.app/Contents"
mkdir -p "$test_bundle/MacOS" "$test_bundle/Resources" .build/regressions
cp -R Resources/Characters "$test_bundle/Resources/"
xcrun swiftc -swift-version 5 -O -parse-as-library -I .build/local -L .build/local -lPetbittyCore \
  -Xlinker -rpath -Xlinker "$PWD/.build/local" \
  Sources/PetbittyApp/DisplayOptions.swift Sources/PetbittyApp/Preferences.swift Sources/PetbittyApp/SpriteStore.swift Sources/PetbittyApp/AtlasAlignment.swift Sources/PetbittyApp/BalloonGeometry.swift \
  Tests/RuntimeRegressionChecks.swift -o "$test_bundle/MacOS/RuntimeChecks"
test_data="$(mktemp -d "${TMPDIR:-/tmp}/petbitty-runtime.XXXXXX")"
PETBITTY_DATA_DIR="$test_data" "$test_bundle/MacOS/RuntimeChecks" "$PWD/.build/regressions" "$@"
if [[ "${1:-}" != "--record-only" && "${1:-}" != "--geometry-only" ]]; then
  source scripts/app-support-sources.sh
  xcrun swiftc -swift-version 5 -O -parse-as-library -I .build/local -L .build/local -lPetbittyCore \
    -Xlinker -rpath -Xlinker "$PWD/.build/local" \
    "${app_support[@]}" \
    Tests/ScheduledBalloonChecks.swift -o "$test_bundle/MacOS/ScheduledChecks"
  PETBITTY_DATA_DIR="$test_data" "$test_bundle/MacOS/ScheduledChecks"
fi
