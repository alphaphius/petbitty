#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/build-core.sh
source scripts/app-support-sources.sh
xcrun swiftc -swift-version 5 -O -parse-as-library -I .build/local -L .build/local -lPetbittyCore -Xlinker -rpath -Xlinker "$PWD/.build/local" "${app_support[@]}" Tests/CompanionStoreChecks.swift -o .build/checks/companion-store-checks
.build/checks/companion-store-checks
