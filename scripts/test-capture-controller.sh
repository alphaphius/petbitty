#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/checks
xcrun swiftc -swift-version 5 -parse-as-library Sources/PetbittyApp/DashboardChrome.swift Sources/PetbittyApp/CaptureSelectionToolbar.swift Sources/PetbittyApp/CaptureController.swift Tests/CaptureControllerChecks.swift -o .build/checks/capture-controller-checks
.build/checks/capture-controller-checks
