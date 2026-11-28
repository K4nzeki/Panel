import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/services.dart';

/// Accurate internet connectivity checks.
///
/// A single source failing (a dead manga site, a blocked domain, or a slow
/// server) must never mark the entire app as "offline". On Android we ask
/// `ConnectivityManager` first; if the OS reports an active validated
/// network—or on other platforms—we also verify via lightweight multi-host
/// DNS/TCP checks when a failure occurs before flipping the global offline
/// state.
class ConnectivityService {
  ConnectivityService._();

  static const _channel = MethodChannel('com.readlist.panel/updater');

  /// Optional override for tests.
  @visibleForTesting
  static Future<bool> Function()? probeOverride;

  static Future<bool>? _inFlight;
  static bool _lastResult = true;
  static DateTime _lastChecked = DateTime.fromMillisecondsSinceEpoch(0);
  static const _cacheTtl = Duration(seconds: 4);

  /// Clears cached probe results (useful when user explicitly taps Retry).
  static void invalidate() {
    _lastChecked = DateTime.fromMillisecondsSinceEpoch(0);
  }

  /// Marks connectivity as confirmed online after any successful network call.
  static void markOnline() {
    _lastResult = true;
    _lastChecked = DateTime.now();
  }

  /// Returns whether the device currently has working internet access.
  static Future<bool> isOnline({bool force = false}) {
    if (!force && DateTime.now().difference(_lastChecked) < _cacheTtl) {
      return Future.value(_lastResult);
    }
    if (_inFlight != null) return _inFlight!;
    final f = _check().then((v) {
      _lastResult = v;
      _lastChecked = DateTime.now();
      return v;
    }).whenComplete(() => _inFlight = null);
    return _inFlight = f;
  }

  /// What Android says about the active network, or null when it can't
  /// say (older native side, tests).
  static Future<NativeNetwork?> _nativeState() async {
    try {
      final v = await _channel
          .invokeMethod<int>('networkState')
          .timeout(const Duration(seconds: 2));
      return nativeNetworkFrom(v);
    } catch (_) {
      return null;
    }
  }

  static Future<bool> _check() async {
    final override = probeOverride;
    if (override != null) {
      try {
        return await override();
      } catch (_) {
        return false;
      }
    }
    if (kIsWeb) return true;

    // On Android, ConnectivityManager gives an instant OS-level answer —
    // but only "no network at all" is trusted as offline. A network Android
    // hasn't validated (private DNS, carriers or Wi-Fi that block Google's
    // check) often works fine, so that is checked below instead of being
    // reported as offline (the old false "You're offline").
    if (Platform.isAndroid) {
      final state = await _nativeState();
      if (state == NativeNetwork.none) return false;
      if (state == NativeNetwork.validated) return true;
    }

    // Multi-endpoint DNS lookup fallback: succeed if ANY reliable host resolves.
    // Asked at the same time (not one after another): a slow resolver
    // doesn't keep the answer waiting 3 s per host.
    final lookups = [
      for (final host in const ['one.one.one.one', 'dns.google', 'api.mangadex.org'])
        InternetAddress.lookup(host)
            .timeout(const Duration(seconds: 3))
            .then((res) => res.isNotEmpty && res.first.rawAddress.isNotEmpty)
            .catchError((Object _) => false),
    ];
    final done = Completer<bool>();
    var left = lookups.length;
    for (final f in lookups) {
      f.then((ok) {
        if (ok && !done.isCompleted) done.complete(true);
        if (--left == 0 && !done.isCompleted) done.complete(false);
      });
    }
    return done.future;
  }

  /// Seconds to wait before asking again after the [attempt]th check that
  /// found no connection (0-based): 5, 10, 20, 40, 60, 60… — quick to notice
  /// the connection coming back, without polling the phone awake.
  static Duration retryDelay(int attempt) {
    final a = attempt < 0 ? 0 : (attempt > 4 ? 4 : attempt);
    final s = 5 * (1 << a);
    return Duration(seconds: s > 60 ? 60 : s);
  }
}

/// Android's view of the active network (see MainActivity.networkState).
enum NativeNetwork { none, unvalidated, validated }

@visibleForTesting
NativeNetwork? nativeNetworkFrom(Object? v) => switch (v) {
      0 => NativeNetwork.none,
      1 => NativeNetwork.unvalidated,
      2 => NativeNetwork.validated,
      _ => null,
    };
