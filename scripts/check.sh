#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build/tmp .build/check-cache
export TMPDIR="$PWD/.build/tmp" CLANG_MODULE_CACHE_PATH="$PWD/.build/check-cache"
swiftc -swift-version 6 -O SafeEyeCore/*.swift Tests/CoreChecks.swift -o .build/core-checks
.build/core-checks "$@"
swiftc -swift-version 6 -O SafeEyeCore/*.swift Tests/FalsePositiveChecks.swift -o .build/false-positive-checks
.build/false-positive-checks
swiftc -swift-version 6 SafeEyeTests/DeliveryCheck.swift scripts/test-delivery.swift -o .build/test-delivery
.build/test-delivery
if grep -nE '(^|[^[:alnum:]_])(NSLog|os_log|Logger|print|debugPrint|dump)[ (]' SafeEyeApp/*.swift Integrations/PasteGuard/*.swift SafeEyeCore/*.swift SafeEyeTests/*.swift SafeEyeReceiver/*.swift; then
    echo "Unexpected logging call"
    exit 1
fi
echo "No matching logging calls"
swiftc -swift-version 6 -O SafeEyeCore/*.swift Benchmarks/Scan.swift -o .build/benchmark
.build/benchmark
