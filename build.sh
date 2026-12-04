#!/usr/bin/env bash
# Builds both release distributions. Signing credentials stay in android/key.properties.
set -e
cd "$(dirname "$0")"

flutter clean
flutter pub get
flutter analyze
flutter test

flutter build appbundle --release --flavor play --dart-define=STORE=play
flutter build apk --release --flavor sideload --dart-define=STORE=sideload

VERSION=$(grep '^version:' pubspec.yaml | awk '{print $2}' | cut -d'+' -f1)
APK="build/app/outputs/flutter-apk/app-sideload-release.apk"
cp "$APK" "build/app/outputs/flutter-apk/Panel-${VERSION}.apk"

echo
echo "Play AAB: build/app/outputs/bundle/playRelease/app-play-release.aab"
echo "Sideload APK: build/app/outputs/flutter-apk/Panel-${VERSION}.apk"
