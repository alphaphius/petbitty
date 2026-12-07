#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/build-core.sh
test_bundle="$PWD/.build/checks/PetbittyChecks.app/Contents"
mkdir -p "$test_bundle/MacOS" "$test_bundle/Resources"
cp -R Resources/Characters "$test_bundle/Resources/"
source scripts/app-support-sources.sh
xcrun swiftc -swift-version 5 -parse-as-library -I .build/local -L .build/local -lPetbittyCore \
  -Xlinker -rpath -Xlinker "$PWD/.build/local" \
  "${app_support[@]}" Tests/AppChecks.swift \
  -o "$test_bundle/MacOS/PetbittyChecks"
test_data="$(mktemp -d "${TMPDIR:-/tmp}/petbitty-checks.XXXXXX")"
PETBITTY_DATA_DIR="$test_data" "$test_bundle/MacOS/PetbittyChecks" "$@"
printf 'Isolated check data: %s\n' "$test_data"
