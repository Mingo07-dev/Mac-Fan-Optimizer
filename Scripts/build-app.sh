#!/bin/sh
# Builds "Mac Fan Optimizer.app" into ./build (release, ad-hoc signed).
# Usage: Scripts/build-app.sh [--install]   (--install copies it to /Applications)
set -eu
cd "$(dirname "$0")/.."

swift build -c release --product MacFanOptimizer
swift build -c release --product fanhelper

APP="build/Mac Fan Optimizer.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/MacFanOptimizer "$APP/Contents/MacOS/MacFanOptimizer"
cp .build/release/fanhelper "$APP/Contents/Resources/fanhelper"
cp Resources/install-helper.sh "$APP/Contents/Resources/install-helper.sh"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

VERSION="1.0.0"
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Mac Fan Optimizer</string>
    <key>CFBundleDisplayName</key><string>Mac Fan Optimizer</string>
    <key>CFBundleIdentifier</key><string>com.mingo.macfanoptimizer</string>
    <key>CFBundleExecutable</key><string>MacFanOptimizer</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>LSUIElement</key><true/>
    <key>NSAppleEventsUsageDescription</key><string>Serve per installare l'helper che controlla le ventole.</string>
</dict>
</plist>
EOF

codesign --force --sign - "$APP/Contents/Resources/fanhelper"
codesign --force --deep --sign - "$APP"
echo "Built $APP"

if [ "${1:-}" = "--install" ]; then
    pkill -x MacFanOptimizer 2>/dev/null || true
    rm -rf "/Applications/Mac Fan Optimizer.app"
    cp -R "$APP" /Applications/
    echo "Installed in /Applications"
fi
