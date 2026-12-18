set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
target=arm64-apple-macos14.0
xcrun clang -target "$target" -O3 -IVendor/zstd -c Sources/Native.c -o .build/Native.o
flags=(-target "$target" -swift-version 5 -O -whole-module-optimization -import-objc-header Sources/Native.h .build/Native.o Vendor/zstd/libzstd.a -lsqlite3)
core=(Sources/Models.swift Sources/References.swift Sources/Inventory.swift Sources/Safety.swift Sources/LiveMonitor.swift Sources/RefreshPolicy.swift)
