#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/checks
xcrun swiftc -swift-version 5 -parse-as-library Sources/PetbittyApp/CaptureEngine.swift Tests/CaptureGeometryChecks.swift -o .build/checks/capture-geometry-checks
.build/checks/capture-geometry-checks
