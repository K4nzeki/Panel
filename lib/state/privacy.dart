import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/browse_cache.dart';
import 'providers.dart';

// ---------------------------------------------------------------------------
// Biometric / Fingerprint unlock for Incognito access
// ---------------------------------------------------------------------------

class BiometricAuthResult {
  const BiometricAuthResult({
    required this.ok,
    this.unavailable = false,
    this.error,
  });

  final bool ok;
  final bool unavailable;
  final String? error;
}

class BiometricAuth {
  BiometricAuth._();

  static const _channel = MethodChannel('com.readlist.panel/updater');

  static bool get supported => !kIsWeb && Platform.isAndroid;

  /// Whether there is anything to verify against: a screen lock (PIN,
  /// pattern, password) or biometrics (which need a screen lock to enroll).
  /// False off Android or with no screen lock, so Incognito just opens.
  static Future<bool> canAuthenticate() async {
    if (!supported) return false;
    try {
      return await _channel.invokeMethod<bool>('hasDeviceCredential') ?? false;
    } on PlatformException {
      return true; // can't tell: keep the lock and let the prompt decide
    } on MissingPluginException {
      return true;
    }
  }

  static Future<BiometricAuthResult> authenticate({
    String title = 'Unlock Incognito',
    String subtitle = 'Verify your fingerprint or device lock',
  }) async {
    if (!supported) {
      return const BiometricAuthResult(
        ok: false,
        unavailable: true,
        error: 'Biometric authentication is not supported on this platform',
      );
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'authenticateBiometric',
        {'title': title, 'subtitle': subtitle},
      );
      if (raw == null) {
        return const BiometricAuthResult(
          ok: false,
          error: 'Authentication failed',
        );
      }
      return BiometricAuthResult(
        ok: raw['ok'] == true,
        unavailable: raw['unavailable'] == true,
        error: raw['error'] as String?,
      );
    } on MissingPluginException {
      return const BiometricAuthResult(
        ok: false,
        unavailable: true,
        error: 'Biometric authentication is unavailable',
      );
    } on PlatformException catch (e) {
      return BiometricAuthResult(
        ok: false,
        error: e.message ?? 'Authentication failed',
      );
    }
  }
}

/// Session unlock state for the Incognito tab. Automatically re-locks when
/// the app moves to the background.
class IncognitoLockNotifier extends Notifier<bool> {
  AppLifecycleListener? _lifecycle;

  @override
  bool build() {
    _lifecycle?.dispose();
    try {
      _lifecycle = AppLifecycleListener(
        onHide: lock,
        onPause: lock,
      );
    } catch (_) {}
    ref.onDispose(() => _lifecycle?.dispose());
    return false;
  }

  void unlock() => state = true;

  void lock() {
    // What was browsed in Incognito doesn't outlive the unlock.
    BrowseCache.incognito.clear();
    if (state) state = false;
  }
}

final incognitoUnlockedProvider =
    NotifierProvider<IncognitoLockNotifier, bool>(IncognitoLockNotifier.new);

// ---------------------------------------------------------------------------
// Incognito tab visibility and the 18+ tip
// ---------------------------------------------------------------------------

/// Whether the Incognito tab is shown in the bottom bar. On by default.
class ShowIncognitoTabNotifier extends Notifier<bool> {
  static const _key = 'show_incognito_tab_v1';

  @override
  bool build() => ref.read(sharedPrefsProvider).getBool(_key) ?? true;

  Future<void> set(bool on) async {
    if (state == on) return;
    state = on;
    await ref.read(sharedPrefsProvider).setBool(_key, on);
  }
}

final showIncognitoTabProvider =
    NotifierProvider<ShowIncognitoTabNotifier, bool>(
        ShowIncognitoTabNotifier.new);

/// Incognito Saved layout: grid (true) or list (false). Only this layout
/// flag is stored; no titles, searches or history.
class IncognitoGridNotifier extends Notifier<bool> {
  static const _key = 'incognito_grid_v1';

  @override
  bool build() => ref.read(sharedPrefsProvider).getBool(_key) ?? false;

  Future<void> set(bool grid) async {
    if (state == grid) return;
    state = grid;
    await ref.read(sharedPrefsProvider).setBool(_key, grid);
  }
}

final incognitoGridProvider =
    NotifierProvider<IncognitoGridNotifier, bool>(IncognitoGridNotifier.new);

/// The "move your 18+ extensions to Incognito?" tip was dismissed.
class NsfwTipDismissedNotifier extends Notifier<bool> {
  static const _key = 'nsfw_tip_dismissed_v1';

  @override
  bool build() => ref.read(sharedPrefsProvider).getBool(_key) ?? false;

  Future<void> dismiss() async {
    state = true;
    await ref.read(sharedPrefsProvider).setBool(_key, true);
  }
}

final nsfwTipDismissedProvider =
    NotifierProvider<NsfwTipDismissedNotifier, bool>(
        NsfwTipDismissedNotifier.new);
