#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/checks
xcrun swiftc -swift-version 5 -parse-as-library Sources/PetbittyApp/CaptureAnnotations.swift Sources/PetbittyApp/CaptureEngine.swift Sources/PetbittyApp/CaptureStore.swift Tests/CaptureCanvasChecks.swift -o .build/checks/capture-canvas-checks
.build/checks/capture-canvas-checks
