#!/bin/sh
# Builds Dotless.app (universal, ad-hoc signed) into ./build
set -e
cd "$(dirname "$0")"
APP=build/Dotless.app
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
for a in arm64 x86_64; do
  xcrun swiftc -parse-as-library -O -swift-version 5 -target $a-apple-macos13.0 Sources/Dotless.swift -o build/Dotless-$a
done
lipo -create build/Dotless-arm64 build/Dotless-x86_64 -output "$APP/Contents/MacOS/Dotless" && rm build/Dotless-*
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Dotless</string>
  <key>CFBundleDisplayName</key><string>Dotless</string>
  <key>CFBundleIdentifier</key><string>io.mes28.dotless</string>
  <key>CFBundleExecutable</key><string>Dotless</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Dotless opens Finder windows on the screen you are using when "Quit Finder" is on.</string>
</dict></plist>
PL
codesign --force --deep -s - "$APP"
(cd build && ditto -c -k --keepParent Dotless.app Dotless.zip)
echo "built $APP"
