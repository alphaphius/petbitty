#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/build-core.sh
xcrun swiftc -swift-version 5 -parse-as-library -I .build/local -L .build/local -lPetbittyCore -Xlinker -rpath -Xlinker "$PWD/.build/local" Sources/PetbittyApp/DisplayOptions.swift Sources/PetbittyApp/Preferences.swift Sources/PetbittyApp/FileShelf.swift Tests/ShelfChecks.swift -o .build/checks/shelf-checks
.build/checks/shelf-checks
