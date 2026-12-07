#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/build-core.sh
test_bundle="$PWD/.build/checks/SettingsChecks.app/Contents"
mkdir -p "$test_bundle/MacOS" "$test_bundle/Resources" .build/regressions
cp -R Resources/Characters "$test_bundle/Resources/"
# Open the actual production SettingsView directly on System Info in this test
# fixture. Only the initial tab changes; all controls and bindings are unchanged.
mode="${1:---timing}"
python3 - <<'PYSETTINGS'
from pathlib import Path
source = Path('Sources/PetbittyApp/SettingsView.swift').read_text()
marker = '@State private var page: Page = .characters'
assert source.count(marker) == 1
fixture = source.replace(marker, '@State private var page: Page = Page(rawValue: ProcessInfo.processInfo.environment["PETBITTY_TEST_PAGE"] ?? "Characters") ?? .characters')
target = Path('.build/checks/SettingsView.swift')
if not target.exists() or target.read_text() != fixture:
    target.write_text(fixture)
PYSETTINGS
page="System Info"
case "$mode" in
  --gallery) page="Characters" ;;
  --position) page="Display" ;;
  --daily|--lists) page="Daily Tools" ;;
  --shelf) page="File Shelf" ;;
  --weather) page="City & Weather" ;;
  --automation) page="Modes & Rules" ;;
  --connections) page="Connections" ;;
esac
source scripts/app-support-sources.sh
settings_rebuild=false
[[ -x "$test_bundle/MacOS/SettingsChecks" ]] || settings_rebuild=true
for source_file in "${app_support[@]}" .build/checks/SettingsView.swift Tests/SettingsTimingChecks.swift .build/local/libPetbittyCore.dylib scripts/test-settings.sh; do
  [[ ! "$source_file" -nt "$test_bundle/MacOS/SettingsChecks" ]] || settings_rebuild=true
done
if [[ "$settings_rebuild" == true ]]; then
xcrun swiftc -swift-version 5 -O -parse-as-library -I .build/local -L .build/local -lPetbittyCore \
  -Xlinker -rpath -Xlinker "$PWD/.build/local" \
  "${app_support[@]}" .build/checks/SettingsView.swift \
  Tests/SettingsTimingChecks.swift -o "$test_bundle/MacOS/SettingsChecks"
fi
test_data="$(mktemp -d "${TMPDIR:-/tmp}/petbitty-settings.XXXXXX")"
output="system-timing"
case "$mode" in --daily|--lists|--shelf|--weather|--automation|--connections) output="${mode#--}" ;; esac
[[ "$mode" != "--gallery" ]] || output="characters-five"
[[ "$mode" != "--position" ]] || output="position"
[[ "$mode" != "--metrics" ]] || output="system-metrics"
PETBITTY_TEST_PAGE="$page" PETBITTY_DATA_DIR="$test_data" "$test_bundle/MacOS/SettingsChecks" "$PWD/.build/regressions/$output.png" "$mode"
