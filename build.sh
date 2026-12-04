#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
app="$PWD/build/WorkLog.app"
ext="$app/Contents/PlugIns/WorkLogWidget.appex"
identity="${WORKLOG_SIGN_IDENTITY:--}"
team="${WORKLOG_TEAM_ID:-}"
group="group.local.onieony.WorkLog"
if [[ -n "$team" || "$identity" != "-" ]]; then
    if [[ ! "$team" =~ '^[A-Z0-9]{10}$' || "$identity" == "-" ]]; then
        echo "Set both WORKLOG_TEAM_ID (10-character Apple Team ID) and WORKLOG_SIGN_IDENTITY." >&2
        exit 1
    fi
    group="$team.local.onieony.WorkLog"
fi
mkdir -p "$app/Contents/MacOS" "$ext/Contents/MacOS"
xcrun swiftc -target "$(uname -m)-apple-macosx14.0" -swift-version 6 Sources/Core.swift Sources/WidgetSnapshot.swift Sources/App.swift -o "$app/Contents/MacOS/WorkLog"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>WorkLog</string>
<key>CFBundleIdentifier</key><string>local.onieony.WorkLog</string>
<key>CFBundleName</key><string>작업일지</string>
<key>CFBundleDisplayName</key><string>작업일지</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.2.2</string>
<key>CFBundleVersion</key><string>4</string>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>local.onieony.WorkLog.calendar</string><key>CFBundleURLSchemes</key><array><string>worklog</string></array></dict></array>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
/usr/bin/plutil -lint "$app/Contents/Info.plist"
xcrun swiftc -target "$(uname -m)-apple-macosx14.0" -swift-version 6 -application-extension -parse-as-library -Xlinker -e -Xlinker _NSExtensionMain Sources/Core.swift Sources/WidgetSnapshot.swift Widget/WorkLogDailyWidget.swift -o "$ext/Contents/MacOS/WorkLogWidget"
cp Widget/Info.plist "$ext/Contents/Info.plist"
for info in "$app/Contents/Info.plist" "$ext/Contents/Info.plist"; do
    /usr/bin/plutil -insert WorkLogAppGroup -string "$group" "$info"
    /usr/bin/plutil -lint "$info"
done
for target in Host Extension; do
    cp "Widget/$target.entitlements" "build/$target.entitlements"
    /usr/bin/plutil -replace 'com\.apple\.security\.application-groups' -json "[\"$group\"]" "build/$target.entitlements"
done
/usr/bin/codesign --force --sign "$identity" --entitlements build/Extension.entitlements "$ext"
/usr/bin/codesign --force --sign "$identity" --entitlements build/Host.entitlements "$app"
if [[ -n "$team" ]]; then
    for bundle in "$app" "$ext"; do
        /usr/bin/codesign -dv "$bundle" 2>&1 | grep -Fx "TeamIdentifier=$team"
    done
fi
/usr/bin/codesign --verify --deep --strict "$app"
echo "$app"
