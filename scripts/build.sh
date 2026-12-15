#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build/tmp .build/cache
export TMPDIR="$PWD/.build/tmp" CLANG_MODULE_CACHE_PATH="$PWD/.build/cache"
if [ ! -s .build/LocalTeam.xcconfig ]; then sh scripts/team.sh; fi
xcodebuild -project SafeEye.xcodeproj -scheme SafeEye -configuration Debug -derivedDataPath "$PWD/.build" -destination 'platform=macOS,arch=arm64' build
