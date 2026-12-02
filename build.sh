#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
app="$PWD/build/WorkLog.app"
mkdir -p "$app/Contents/MacOS"
xcrun swiftc -target "$(uname -m)-apple-macosx14.0" -swift-version 6 Sources/Core.swift Sources/App.swift -o "$app/Contents/MacOS/WorkLog"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>WorkLog</string>
<key>CFBundleIdentifier</key><string>local.onieony.WorkLog</string>
<key>CFBundleName</key><string>작업일지</string>
<key>CFBundleDisplayName</key><string>작업일지</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
/usr/bin/plutil -lint "$app/Contents/Info.plist"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify "$app"
echo "$app"
