#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/checks
xcrun swiftc -swift-version 5 Sources/Petbitty/*.swift Tests/CompanionToolsChecks.swift -o .build/checks/tools-checks
.build/checks/tools-checks
