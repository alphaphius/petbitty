#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/checks
xcrun swiftc -swift-version 5 -parse-as-library Sources/PetbittyApp/CaptureRecordingStatus.swift Tests/RecordingStatusChecks.swift -o .build/checks/recording-status-checks
.build/checks/recording-status-checks
