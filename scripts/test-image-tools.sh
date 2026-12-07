#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/checks
xcrun swiftc -swift-version 5 -parse-as-library Sources/PetbittyApp/ImageToolEngine.swift Tests/ImageToolsChecks.swift -o .build/checks/image-tools
.build/checks/image-tools
