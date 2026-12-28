#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/regressions
swiftc Sources/SSHTunnel/System.swift Sources/SSHTunnel/TunnelConfiguration.swift Sources/SSHTunnel/PanGPSStatus.swift \
    Tests/GlobalProtectRegression/main.swift -o .build/regressions/GlobalProtectRegression
.build/regressions/GlobalProtectRegression "$@"
