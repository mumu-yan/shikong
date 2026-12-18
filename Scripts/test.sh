#!/bin/bash
source "$(dirname "$0")/common.sh"
xcrun swiftc -swift-version 5 -target "$target" -import-objc-header Tests/Bridge.h .build/Native.o Vendor/zstd/libzstd.a -lsqlite3 "${core[@]}" Tests/Checks.swift -o .build/tests
.build/tests
xcrun swiftc "${flags[@]}" "${core[@]}" Tests/MonitorChecks.swift -o .build/monitor-tests
.build/monitor-tests
