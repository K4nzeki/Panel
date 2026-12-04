#!/usr/bin/env bash
# Builds Panel for release. Stops at the first step that fails.
# Output: build/app/outputs/flutter-apk/Panel-<version>.apk
set -e
cd "$(dirname "$0")"


flutter upgrade
flutter analyze
flutter test
flutter pub get
flutter clean
flutter build apk --release

VERSION=$(grep '^version:' pubspec.yaml | awk '{print $2}' | cut -d'+' -f1)
cp build/app/outputs/flutter-apk/app-release.apk "build/app/outputs/flutter-apk/Panel-${VERSION}.apk"

echo
echo "Done. Upload this file to the GitHub release:"
ls build/app/outputs/flutter-apk/Panel-*.apk
