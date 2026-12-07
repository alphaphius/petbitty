#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/audio-work
xcrun swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macosx14.0" Sources/PetbittyApp/SystemAudioMixer.swift Tests/SystemAudioMixerChecks.swift -o .build/audio-work/audio-mixer-checks
.build/audio-work/audio-mixer-checks
