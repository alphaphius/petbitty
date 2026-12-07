#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/checks
xcrun swiftc -swift-version 5 Sources/Petbitty/*.swift Tests/ActionDirectorChecks.swift -o .build/checks/action-director-checks
.build/checks/action-director-checks
