#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
swiftc -swift-version 5 Sources/IntervalClock.swift Sources/FileAudit.swift Sources/History.swift Sources/MetadataScan.swift Tests/AuditFixtures.swift Tests/main.swift -o "$work/audit-tests"
"$work/audit-tests"
