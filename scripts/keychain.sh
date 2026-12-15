#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build/tmp .build/cache
export TMPDIR="$PWD/.build/tmp" CLANG_MODULE_CACHE_PATH="$PWD/.build/cache"
# Isolate both persistence identifiers. Never compile against the live service.
sed -e 's/"pl.safeeye.local"/isolatedService/g' -e 's/"hasProtected"/isolatedService/g' SafeEyeCore/Protected.swift > .build/Isolated.swift
if grep -q 'pl.safeeye.local\|hasProtected' .build/Isolated.swift; then exit 1; fi
echo 'let isolatedService = "pl.safeeye.test." + UUID().uuidString' >> .build/Isolated.swift
swiftc -swift-version 6 .build/Isolated.swift SafeEyeCore/Scanner.swift Tests/KeychainCheck.swift -o .build/test-keychain
.build/test-keychain
