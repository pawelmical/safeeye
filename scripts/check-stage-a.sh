#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
sh scripts/check.sh
export TMPDIR="$PWD/.build/tmp" CLANG_MODULE_CACHE_PATH="$PWD/.build/check-cache"
swiftc -swift-version 6 SafeEyeCore/*.swift Integrations/PasteGuard/AppAccess.swift Tests/CompatibilityChecks.swift -o .build/compatibility
.build/compatibility
swiftc -swift-version 6 SafeEyeCore/*.swift Tests/TransactionChecks.swift -o .build/transaction
.build/transaction
swiftc -swift-version 6 SafeEyeCore/*.swift Tests/HealthChecks.swift -o .build/health
.build/health
swiftc -parse-as-library -swift-version 6 Tests/IdentityChecks.swift Integrations/PasteGuard/AppCatalog.swift -o .build/identity
.build/identity
swiftc -swift-version 6 -O SafeEyeCore/*.swift Integrations/PasteGuard/Clipboard.swift Tests/ClipboardChecks.swift -o .build/clip-a
.build/clip-a --native
swiftc -swift-version 6 SafeEyeCore/*.swift Integrations/PasteGuard/Clipboard.swift SafeEyeApp/Warning.swift Tests/WarningChecks.swift -o .build/warning-checks
.build/warning-checks
swiftc -swift-version 6 -O SafeEyeCore/*.swift Integrations/PasteGuard/Clipboard.swift Tests/EverydayChecks.swift -o .build/everyday
.build/everyday
swiftc -swift-version 6 Integrations/PasteGuard/Destination.swift Tests/DestinationChecks.swift -o .build/destination
.build/destination
# The three reviewed writes are Debug driver output (results and clipboard diagnosis)
# and two Debug instrumentation sites.
grep -n 'FileHandle.standard' SafeEyeApp/*.swift Integrations/PasteGuard/*.swift SafeEyeCore/*.swift SafeEyeReceiver/*.swift
test "$(grep -h 'FileHandle.standard' SafeEyeApp/*.swift Integrations/PasteGuard/*.swift SafeEyeCore/*.swift SafeEyeReceiver/*.swift | wc -l)" -eq 3
swiftc -swift-version 6 SafeEyeReceiver/Fixture.swift Tests/FixtureChecks.swift -o .build/fixture
.build/fixture
