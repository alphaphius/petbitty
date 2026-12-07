#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/build-core.sh
mkdir -p .build/checks
xcrun swiftc -swift-version 5 -parse-as-library -I .build/local -L .build/local -lPetbittyCore -Xlinker -rpath -Xlinker "$PWD/.build/local" Tests/DashboardChecks.swift -o .build/checks/dashboard-checks
.build/checks/dashboard-checks
