#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/build-core.sh
source scripts/app-support-sources.sh
bundle="$PWD/.build/checks/DisplayChecks.app/Contents"
mkdir -p "$bundle/MacOS" "$bundle/Resources" .build/regressions
cp -R Resources/Characters "$bundle/Resources/"
xcrun swiftc -swift-version 5 -parse-as-library -I .build/local -L .build/local -lPetbittyCore -Xlinker -rpath -Xlinker "$PWD/.build/local" "${app_support[@]}" Tests/DisplayRuntimeChecks.swift -o "$bundle/MacOS/DisplayChecks"
task_data="$(mktemp -d "${TMPDIR:-/tmp}/petbitty-display.XXXXXX")"
trap 'rm -rf "$task_data"' EXIT
PETBITTY_DATA_DIR="$task_data" "$bundle/MacOS/DisplayChecks" "$PWD/.build/regressions/display-capture.png"
