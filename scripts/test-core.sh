#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/checks
xcrun swiftc -swift-version 5 Sources/Petbitty/*.swift Tests/CoreChecks.swift -o .build/checks/core-checks
.build/checks/core-checks
