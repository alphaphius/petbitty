#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/checks
xcrun swiftc -swift-version 5 -parse-as-library Sources/PetbittyApp/DashboardChrome.swift Sources/PetbittyApp/CaptureAnnotations.swift Sources/PetbittyApp/CaptureEngine.swift Sources/PetbittyApp/CaptureStore.swift Sources/PetbittyApp/CaptureSelectionToolbar.swift Sources/PetbittyApp/CaptureController.swift Sources/PetbittyApp/CaptureEditorCanvas.swift Sources/PetbittyApp/CaptureViews.swift Tests/CaptureUIChecks.swift -o .build/checks/capture-ui-checks
.build/checks/capture-ui-checks
