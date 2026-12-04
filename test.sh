#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
mkdir -p build
xcrun swiftc -swift-version 6 Sources/Core.swift Sources/WidgetSnapshot.swift Tests/Verify.swift -o build/verify
build/verify "$@"
