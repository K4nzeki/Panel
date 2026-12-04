#!/usr/bin/env bash
# Builds a locally installable sideload release APK.
set -e
cd "$(dirname "$0")"

flutter clean
flutter pub get
flutter analyze
flutter test

flutter build apk --release --flavor sideload --dart-define=STORE=sideload

VERSION=$(grep '^version:' pubspec.yaml | awk '{print $2}' | cut -d'+' -f1)
APK="build/app/outputs/flutter-apk/app-sideload-release.apk"
cp "$APK" "build/app/outputs/flutter-apk/Panel-${VERSION}.apk"

echo
echo "Sideload APK: build/app/outputs/flutter-apk/Panel-${VERSION}.apk"
