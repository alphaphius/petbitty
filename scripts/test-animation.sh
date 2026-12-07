#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
for source in Sources/Petbitty/AnimationTimeline.swift Sources/Petbitty/SmoothEdgeWalker.swift; do
    if [[ ! -f "$source" ]]; then
        echo "FAIL: missing animation implementation: $source"
        exit 1
    fi
done
mkdir -p .build/checks
xcrun swiftc -swift-version 5 Sources/Petbitty/AnimationTimeline.swift Sources/Petbitty/SmoothEdgeWalker.swift Tests/AnimationChecks.swift -o .build/checks/animation-checks
.build/checks/animation-checks
