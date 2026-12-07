#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/build-core.sh
mkdir -p .build/checks
xcrun swiftc -swift-version 5 -parse-as-library -I .build/local -L .build/local -lPetbittyCore -Xlinker -rpath -Xlinker "$PWD/.build/local" Sources/PetbittyApp/DisplayOptions.swift Sources/PetbittyApp/Preferences.swift Sources/PetbittyApp/FileShelf.swift Sources/PetbittyApp/ImageToolEngine.swift Sources/PetbittyApp/FileToolsStore.swift Tests/FolderOrderChecks.swift -o .build/checks/folder-order
.build/checks/folder-order
