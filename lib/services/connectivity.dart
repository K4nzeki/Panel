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

    // On Android, ConnectivityManager gives an instant OS-level answer.
    if (Platform.isAndroid) {
      try {
        final hasNet = await _channel
            .invokeMethod<bool>('hasInternet')
            .timeout(const Duration(seconds: 2));
        if (hasNet == false) return false;
        if (hasNet == true) return true;
      } catch (_) {
        // Older native side or unit test without channel: fall back to DNS.
      }
    }

    // Multi-endpoint DNS lookup fallback: succeed if ANY reliable host resolves.
    for (final host in const ['one.one.one.one', 'dns.google', 'api.mangadex.org']) {
      try {
        final res = await InternetAddress.lookup(host)
            .timeout(const Duration(seconds: 3));
        if (res.isNotEmpty && res.first.rawAddress.isNotEmpty) return true;
      } catch (_) {}
    }
    return false;
  }
}
