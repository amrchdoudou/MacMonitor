#!/bin/sh
# Build MacMonitor.app (native, no dependencies)
set -e
cd "$(dirname "$0")"
mkdir -p .cache "MacMonitor.app/Contents/MacOS" "MacMonitor.app/Contents/Resources"
cp Info.plist "MacMonitor.app/Contents/Info.plist"
swiftc -O -module-cache-path "$PWD/.cache" \
  -o "MacMonitor.app/Contents/MacOS/MacMonitor" Sources/*.swift \
  -framework SwiftUI -framework AppKit -framework IOKit
echo -n "APPL????" > "MacMonitor.app/Contents/PkgInfo"
codesign -s - --force "MacMonitor.app" 2>/dev/null || true
echo "Built: MacMonitor/MacMonitor.app ($(stat -f%z MacMonitor.app/Contents/MacOS/MacMonitor) bytes)"
