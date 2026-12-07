#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/local
rebuild=false
compiler_stamp="$(xcrun swiftc --version 2>&1)"
if [[ ! -f .build/local/compiler-version.txt || "$(cat .build/local/compiler-version.txt)" != "$compiler_stamp" ]]; then
  rebuild=true
fi
for source in Sources/Petbitty/*.swift; do
  if [[ ! -f .build/local/PetbittyCore.swiftmodule || ! -f .build/local/libPetbittyCore.dylib || "$source" -nt .build/local/PetbittyCore.swiftmodule ]]; then
    rebuild=true
  fi
done
if [[ "$rebuild" == true ]]; then
  xcrun swiftc -swift-version 5 -O -parse-as-library -emit-library -emit-module \
    -module-name PetbittyCore -target "$(uname -m)-apple-macosx14.0" \
    Sources/Petbitty/*.swift -o .build/local/libPetbittyCore.dylib \
    -emit-module-path .build/local/PetbittyCore.swiftmodule \
    -Xlinker -install_name -Xlinker @rpath/libPetbittyCore.dylib
  printf '%s\n' "$compiler_stamp" > .build/local/compiler-version.txt
fi
