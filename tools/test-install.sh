#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source tools/release-kit-sources.sh
mkdir -p .build
xcrun swiftc ${release_kit_sources[@]+"${release_kit_sources[@]}"} InstallSupport.swift tools/InstallTests.swift -o .build/install-tests
.build/install-tests "$@"
xcrun swiftc ${release_kit_sources[@]+"${release_kit_sources[@]}"} InstallSupport.swift tools/Installer.swift -o .build/installer -framework AppKit
