import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/entry.dart';
import 'providers.dart';

/// Pure-Dart SHA-256 so Hide Lock PIN hashing works offline with zero extra
/// package dependencies.
String _sha256Hex(List<int> input) {
  const k = <int>[
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];
  var h0 = 0x6a09e667, h1 = 0xbb67ae85, h2 = 0x3c6ef372, h3 = 0xa54ff53a;
  var h4 = 0x510e527f, h5 = 0x9b05688c, h6 = 0x1f83d9ab, h7 = 0x5be0cd19;

  int rotr(int x, int n) => ((x & 0xffffffff) >>> n) | ((x << (32 - n)) & 0xffffffff);

  final bitLen = input.length * 8;
  final padded = <int>[...input, 0x80];
  while ((padded.length % 64) != 56) {
    padded.add(0);
  }
  for (var shift = 56; shift >= 0; shift -= 8) {
    padded.add((bitLen >> shift) & 0xff);
  }

  final bytes = Uint8List.fromList(padded);
  final data = ByteData.sublistView(bytes);
  final w = List<int>.filled(64, 0);

  for (var i = 0; i < bytes.length; i += 64) {
    for (var t = 0; t < 16; t++) {
      w[t] = data.getUint32(i + t * 4);
    }
    for (var t = 16; t < 64; t++) {
      final s0 = rotr(w[t - 15], 7) ^ rotr(w[t - 15], 18) ^ (w[t - 15] >>> 3);
      final s1 = rotr(w[t - 2], 17) ^ rotr(w[t - 2], 19) ^ (w[t - 2] >>> 10);
      w[t] = (w[t - 16] + s0 + w[t - 7] + s1) & 0xffffffff;
    }
    var a = h0, b = h1, c = h2, d = h3, e = h4, f = h5, g = h6, h = h7;
    for (var t = 0; t < 64; t++) {
      final s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
      final ch = (e & f) ^ ((~e & 0xffffffff) & g);
      final temp1 = (h + s1 + ch + k[t] + w[t]) & 0xffffffff;
      final s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = (s0 + maj) & 0xffffffff;
      h = g;
      g = f;
      f = e;
      e = (d + temp1) & 0xffffffff;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & 0xffffffff;
    }
    h0 = (h0 + a) & 0xffffffff;
    h1 = (h1 + b) & 0xffffffff;
    h2 = (h2 + c) & 0xffffffff;
    h3 = (h3 + d) & 0xffffffff;
    h4 = (h4 + e) & 0xffffffff;
    h5 = (h5 + f) & 0xffffffff;
    h6 = (h6 + g) & 0xffffffff;
    h7 = (h7 + h) & 0xffffffff;
  }

  String hex32(int v) => v.toRadixString(16).padLeft(8, '0');
  return '${hex32(h0)}${hex32(h1)}${hex32(h2)}${hex32(h3)}'
      '${hex32(h4)}${hex32(h5)}${hex32(h6)}${hex32(h7)}';
}

@immutable
class HideLockState {
  const HideLockState({
    this.enabled = false,
    this.hasPin = false,
    this.lockApp = false,
    this.unlocked = false,
    this.hiddenEntryIds = const {},
    this.hiddenStatuses = const {},
  });

  /// Hide Lock feature is enabled.
  final bool enabled;

  /// User has configured a PIN passcode.
  final bool hasPin;

  /// Also require PIN before showing the app on launch/resume.
  final bool lockApp;

  /// True after unlocking in the current session (resets on background/lock).
  final bool unlocked;

  /// Individual series ids hidden when locked.
  final Set<String> hiddenEntryIds;

  /// Whole statuses (e.g. To Read / Dropped) hidden when locked.
  final Set<EntryStatus> hiddenStatuses;

  /// Whether hidden items are currently concealed.
  bool get isLocked => enabled && hasPin && !unlocked;

  /// Whether the whole app gate should cover the screen right now.
  bool get requiresAppUnlock => isLocked && lockApp;

  bool isEntryHidden(Entry e) =>
      isLocked &&
      (hiddenEntryIds.contains(e.id) || hiddenStatuses.contains(e.status));

  bool isMarkedHidden(String entryId) => hiddenEntryIds.contains(entryId);

  HideLockState copyWith({
    bool? enabled,
    bool? hasPin,
    bool? lockApp,
    bool? unlocked,
    Set<String>? hiddenEntryIds,
    Set<EntryStatus>? hiddenStatuses,
  }) =>
      HideLockState(
        enabled: enabled ?? this.enabled,
        hasPin: hasPin ?? this.hasPin,
        lockApp: lockApp ?? this.lockApp,
        unlocked: unlocked ?? this.unlocked,
        hiddenEntryIds: hiddenEntryIds ?? this.hiddenEntryIds,
        hiddenStatuses: hiddenStatuses ?? this.hiddenStatuses,
      );
}

class HideLockNotifier extends Notifier<HideLockState> {
  static const _pinHashKey = 'hide_lock_pin_v1';
  static const _enabledKey = 'hide_lock_enabled_v1';
  static const _lockAppKey = 'hide_lock_app_v1';
  static const _hiddenIdsKey = 'hide_lock_hidden_ids_v1';
  static const _hiddenStatusesKey = 'hide_lock_hidden_statuses_v1';

  AppLifecycleListener? _lifecycle;

  @override
  HideLockState build() {
    _lifecycle?.dispose();
    _lifecycle = AppLifecycleListener(
      onHide: lock,
      onPause: lock,
    );
    ref.onDispose(() => _lifecycle?.dispose());

    final prefs = ref.read(sharedPrefsProvider);
    final pinHash = prefs.getString(_pinHashKey);
    final hasPin = pinHash != null && pinHash.contains(':');
    final enabled = (prefs.getBool(_enabledKey) ?? false) && hasPin;
    final lockApp = prefs.getBool(_lockAppKey) ?? false;
    final hiddenIds = (prefs.getStringList(_hiddenIdsKey) ?? const []).toSet();
    final hiddenStatuses = {
      for (final raw in prefs.getStringList(_hiddenStatusesKey) ?? const [])
        if (EntryStatus.tryParse(raw) case final s?) s,
    };
    return HideLockState(
      enabled: enabled,
      hasPin: hasPin,
      lockApp: lockApp,
      unlocked: false,
      hiddenEntryIds: hiddenIds,
      hiddenStatuses: hiddenStatuses,
    );
  }

  static String _hashPin(String salt, String pin) {
    // Key stretching: 200 extra SHA-256 rounds over the salted PIN.
    var digest = _sha256Hex(utf8.encode('$salt:$pin'));
    for (var i = 0; i < 200; i++) {
      digest = _sha256Hex(utf8.encode('$digest:$salt'));
    }
    return '$salt:$digest';
  }

  static String _newSalt() {
    final r = Random.secure();
    final b = List<int>.generate(12, (_) => r.nextInt(256));
    return b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Sets a new PIN (4+ digits), enables Hide Lock, and marks this session unlocked.
  Future<void> setPin(String pin) async {
    final clean = pin.trim();
    if (clean.length < 4) {
      throw ArgumentError('PIN must be at least 4 digits.');
    }
    final stored = _hashPin(_newSalt(), clean);
    final prefs = ref.read(sharedPrefsProvider);
    await prefs.setString(_pinHashKey, stored);
    await prefs.setBool(_enabledKey, true);
    state = state.copyWith(hasPin: true, enabled: true, unlocked: true);
  }

  int _failures = 0;
  DateTime? _waitUntil;

  /// How long until another PIN can be tried (after 5 wrong ones in a row
  /// a 30 s wait starts), or null.
  Duration? get retryIn {
    final until = _waitUntil;
    if (until == null) return null;
    final left = until.difference(DateTime.now());
    return left.isNegative ? null : left;
  }

  /// Verifies [pin] and unlocks hidden lists/app for the current session.
  bool unlock(String pin) {
    if (retryIn != null) return false;
    if (!_check(pin)) {
      if (++_failures >= 5) {
        _failures = 0;
        _waitUntil = DateTime.now().add(const Duration(seconds: 30));
      }
      return false;
    }
    _failures = 0;
    _waitUntil = null;
    state = state.copyWith(unlocked: true);
    return true;
  }

  /// Whether [pin] is the saved PIN (changes nothing).
  bool verify(String pin) => retryIn == null && _check(pin);

  bool _check(String pin) {
    final prefs = ref.read(sharedPrefsProvider);
    final stored = prefs.getString(_pinHashKey);
    if (stored == null || !stored.contains(':')) return false;
    final sep = stored.indexOf(':');
    final salt = stored.substring(0, sep);
    return _hashPin(salt, pin.trim()) == stored;
  }

  /// Re-locks hidden lists / app immediately.
  void lock() {
    if (!state.enabled || !state.unlocked) return;
    state = state.copyWith(unlocked: false);
  }

  Future<void> setEnabled(bool on) async {
    if (!state.hasPin && on) return;
    final prefs = ref.read(sharedPrefsProvider);
    await prefs.setBool(_enabledKey, on);
    state = state.copyWith(enabled: on, unlocked: on ? state.unlocked : false);
  }

  Future<void> setLockApp(bool on) async {
    final prefs = ref.read(sharedPrefsProvider);
    await prefs.setBool(_lockAppKey, on);
    state = state.copyWith(lockApp: on);
  }

  Future<void> clearPin() async {
    final prefs = ref.read(sharedPrefsProvider);
    await prefs.remove(_pinHashKey);
    await prefs.setBool(_enabledKey, false);
    await prefs.setBool(_lockAppKey, false);
    state = state.copyWith(
      hasPin: false,
      enabled: false,
      lockApp: false,
      unlocked: false,
    );
  }

  Future<void> toggleEntryHidden(String entryId) async {
    final next = {...state.hiddenEntryIds};
    if (!next.add(entryId)) next.remove(entryId);
    state = state.copyWith(hiddenEntryIds: next);
    await ref
        .read(sharedPrefsProvider)
        .setStringList(_hiddenIdsKey, next.toList());
  }

  Future<void> toggleStatusHidden(EntryStatus status) async {
    final next = {...state.hiddenStatuses};
    if (!next.add(status)) next.remove(status);
    state = state.copyWith(hiddenStatuses: next);
    await ref.read(sharedPrefsProvider).setStringList(
        _hiddenStatusesKey, [for (final s in next) s.label]);
  }
}

final hideLockProvider =
    NotifierProvider<HideLockNotifier, HideLockState>(HideLockNotifier.new);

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
    _lifecycle = AppLifecycleListener(
      onHide: lock,
      onPause: lock,
    );
    ref.onDispose(() => _lifecycle?.dispose());
    return false;
  }

  void unlock() => state = true;

  void lock() {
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
