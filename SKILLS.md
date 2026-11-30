# DESIGNS
/unslop /frontend-design

#Reduced token consumption
/ponytail
/agentmemory-hooks
/caveman
/rtk-tdd
/unslop


# Contributor and agent rules

Run `flutter analyze && flutter test` before every commit. `build.sh` does both.

## Conventions
- UI imports `material_ui`, not `material`. State is Riverpod (`Notifier`, `FutureProvider`).
- Saved settings go through `sharedPrefsProvider`; keys end in `_vN` (bump N when the format changes).
- `lib/services` and `lib/state` never import widgets. Screens read providers and call notifiers; they do no I/O.
- Prefer deleting code to adding options. No new dependency for a few lines.
- Tests are named for the feature (`tap_zones_test.dart`). `release_*_test.dart` holds only checks that belong to one release.

## Versioning
- Bump with `dart run tool/bump_version.dart major|minor|patch`. It edits `pubspec.yaml` and README's "Current" line; `test/version_test.dart` checks they agree.
- Mixed release: use the biggest bump. BUILD (after `+`) always goes up by 1.

## Invariants
- Progress only moves forward (`markReadUpTo`); a new chapter coming out never counts as read in Stats.
- Incognito sources and series are never in the main list, history or Stats. Only the bookmark is kept.
- No PIN lock. Incognito opens with biometrics or the phone's screen lock, and opens directly when neither exists (`BiometricAuth.canAuthenticate`).
- Android extension code (`android/.../ext`, `eu/kanade`) must never throw into Flutter: failures return an error to Dart.
- Caches and prefetchers have a size or count cap. Background work checks connectivity and stops when cancelled.

## Repo hygiene
- Build outputs (`build/`, `android/build/`) are never committed or zipped.
- When sharing a patch, delete removed files by hand: copying changed files over a tree does not remove them.
