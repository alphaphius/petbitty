#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/checks
xcrun swiftc -swift-version 5 Sources/Petbitty/*.swift Tests/ClipMetadataChecks.swift -o .build/checks/clip-metadata-checks
.build/checks/clip-metadata-checks
