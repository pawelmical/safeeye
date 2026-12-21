#!/bin/sh
# Local verification after an OS, SDK or Xcode change. No global clipboard writes.
set -eu
cd "$(dirname "$0")/.."
sw_vers
uname -m
xcodebuild -version
xcrun --show-sdk-version
swiftc --version
git rev-parse --short HEAD
git status --short
sh scripts/check-stage-a.sh
dir="$PWD/.build/compat273"
mkdir -p "$dir"
for config in Debug Release; do
    for target in SafeEye SafeEyeReceiver; do
        log="$dir/$config-$target.log"
        if ! xcodebuild -project SafeEye.xcodeproj -scheme "$target" -configuration "$config" \
            -derivedDataPath "$dir" -destination 'platform=macOS,arch=arm64' build >"$log" 2>&1; then
            echo "Build failed. Inspect $log" >&2
            exit 1
        fi
        codesign --verify --strict "$dir/Build/Products/$config/$target.app"
        echo "PASS $config $target build and signature"
    done
done
echo "Local checks passed. Live delivery, permissions and the menu indicator require separate verification."
echo "See docs/macOS-compatibility.md"
