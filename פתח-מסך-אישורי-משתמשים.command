#!/bin/zsh

set -e

PROJECT="/Users/adamspivak/Desktop/ישראלה-פתח-אותי/Israela.xcodeproj"
SCHEME="ישראלה"
DERIVED_DATA="/private/tmp/israela-admin-sim-build"
APP_PATH="$DERIVED_DATA/Build/Products/Debug-iphonesimulator/Israela.app"
BUNDLE_ID="com.adamspivak.israela"

echo "פותח את מסך אישורי המשתמשים של ישראלה..."
open -a Simulator

BOOTED_DEVICE=$(xcrun simctl list devices booted | awk -F '[()]' '/Booted/ { print $2; exit }')

if [[ -z "$BOOTED_DEVICE" ]]; then
  DEVICE_TO_BOOT=$(xcrun simctl list devices available | awk -F '[()]' '/iPhone/ && !/unavailable/ { print $2; exit }')

  if [[ -z "$DEVICE_TO_BOOT" ]]; then
    echo "לא נמצא סימולטור iPhone זמין. פתח Xcode והתקן iOS Simulator."
    exit 1
  fi

  echo "מדליק סימולטור iPhone..."
  xcrun simctl boot "$DEVICE_TO_BOOT" || true
  sleep 5
fi

if ! xcrun simctl get_app_container booted "$BUNDLE_ID" >/dev/null 2>&1; then
  if [[ ! -d "$APP_PATH" ]]; then
    echo "האפליקציה לא מותקנת. בונה גרסת סימולטור..."
    xcodebuild -project "$PROJECT" -scheme "$SCHEME" -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DERIVED_DATA" build
  fi

  echo "מתקין את ישראלה על הסימולטור..."
  xcrun simctl install booted "$APP_PATH"
fi

echo "מגדיר מצב מפעיל ראשי בסימולטור..."
xcrun simctl spawn booted defaults write "$BUNDLE_ID" forceAdminMode -bool YES
xcrun simctl spawn booted defaults write "$BUNDLE_ID" currentUserId operator-0541234567
xcrun simctl spawn booted defaults write "$BUNDLE_ID" isRegistered -bool YES
xcrun simctl spawn booted defaults write "$BUNDLE_ID" identityVerificationStatus approved

xcrun simctl privacy booted grant contacts "$BUNDLE_ID" >/dev/null 2>&1 || true
xcrun simctl privacy booted grant location-always "$BUNDLE_ID" >/dev/null 2>&1 || true

xcrun simctl terminate booted "$BUNDLE_ID" >/dev/null 2>&1 || true
xcrun simctl launch booted "$BUNDLE_ID" -forceAdminMode

echo "נפתח מסך אישורי המשתמשים. אפשר לסגור את החלון הזה."
