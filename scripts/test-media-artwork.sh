#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/checks
xcrun swiftc -swift-version 5 -O -parse-as-library -I .build/local -L .build/local -lPetbittyCore -Xlinker -rpath -Xlinker "$PWD/.build/local" Sources/PetbittyApp/Integrations.swift Tests/MediaArtworkChecks.swift -o .build/checks/media-artwork-checks
.build/checks/media-artwork-checks
