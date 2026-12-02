import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:panel/models/reader.dart';
import 'package:panel/services/mangadex.dart';
import 'package:panel/services/sources/mangadex_source.dart';
import 'package:panel/services/update_checker.dart';
import 'package:panel/state/providers.dart';
import 'package:panel/state/reader.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A MangaDex whose chapter feed the test controls.
class _Api extends MangaDexService {
  int calls = 0;
  Completer<List<MangaDexChapter>>? gate;
  Object? fail;
  List<MangaDexChapter> feed = const [];

  @override
  Future<List<MangaDexChapter>> chapterFeed(String mangaId,
      {String lang = MangaDexService.language}) async {
    calls++;
    if (gate != null) return gate!.future;
    if (fail != null) throw fail!;
    return feed;
  }
}

MangaDexChapter _c(String n) => MangaDexChapter(id: 'id$n', chapter: n);

Future<(ProviderContainer, _Api)> _setup() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final root = Directory.systemTemp.createTempSync('panel_cc');
  addTearDown(() => root.deleteSync(recursive: true));
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => root.path);
  const link = ReadingLink(
      sourceId: MangaDexSource.sourceId,
      sourceName: 'MangaDex',
      seriesKey: 'm1',
      seriesTitle: 'T');
  SharedPreferences.setMockInitialValues({
    'reading_links_v1': jsonEncode({'e1': link.toJson()}),
  });
  final prefs = await SharedPreferences.getInstance();
  final api = _Api()..feed = [_c('2'), _c('1')];
  final c = ProviderContainer(overrides: [
    sharedPrefsProvider.overrideWithValue(prefs),
    mangaDexProvider.overrideWithValue(api),
  ]);
  addTearDown(c.dispose);
  return (c, api);
}

void main() {
  group('5-hour automatic check', () {
    test('interval is 5 hours and the background job uses it', () {
      expect(UpdateChecker.interval, const Duration(hours: 5));
      final src = File('lib/services/background.dart').readAsStringSync();
      expect(src, contains('frequency: UpdateChecker.interval'));
      expect(src, contains('NetworkType.connected'));
    });

    test('due when never run or after 5 hours, not before', () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      Future<bool> due(int? ms) async {
        SharedPreferences.setMockInitialValues(
            {if (ms != null) 'updates_last_check_v2': ms});
        return UpdateChecker().isDue();
      }

      expect(await due(null), isTrue);
      expect(await due(now - const Duration(hours: 1).inMilliseconds), isFalse);
      expect(await due(now - const Duration(hours: 4, minutes: 59).inMilliseconds),
          isFalse);
      expect(await due(now - const Duration(hours: 5, minutes: 1).inMilliseconds),
          isTrue);
    });

    test('manual refresh forces the check; the automatic one does not', () {
      final p = File('lib/state/providers.dart').readAsStringSync();
      expect(p, contains('if (!force && !await checker.isDue()) return;'));
      expect(p, contains('await checkUpdates(force: true);'));
      expect(p, contains('_refreshChapterLists(all: force)'));
      final u = File('lib/screens/updates_screen.dart').readAsStringSync();
      expect(u, contains('checkUpdates(force: true)'));
    });
  });

  group('chapter list refresh', () {
    test('overlapping refreshes share one request', () async {
      final (c, api) = await _setup();
      final n = c.read(chaptersProvider('e1').notifier);
      c.read(chaptersProvider('e1'));
      api.gate = Completer();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final a = n.refresh(), b = n.refresh();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(api.calls, 1);
      api.gate!.complete(api.feed);
      await Future.wait([a, b]);
      final s = await n.settled();
      expect(s.loading, isFalse);
      expect(s.chapters.length, 2);
      expect(s.fetchedAt, isNotNull);
    });

    test('a manual refresh after the run asks again and picks up new chapters',
        () async {
      final (c, api) = await _setup();
      final n = c.read(chaptersProvider('e1').notifier);
      await n.settled();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await n.settled();
      final before = api.calls;
      api.feed = [_c('3'), _c('2'), _c('1')];
      await n.refresh();
      expect(api.calls, before + 1);
      expect(c.read(chaptersProvider('e1')).chapters.length, 3);
    });

    test('an error or an empty answer keeps the chapters already known',
        () async {
      final (c, api) = await _setup();
      final n = c.read(chaptersProvider('e1').notifier);
      await n.settled();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await n.settled();
      expect(c.read(chaptersProvider('e1')).chapters.length, 2);

      api.fail = const MangaDexException('boom');
      await n.refresh();
      var s = c.read(chaptersProvider('e1'));
      expect(s.chapters.length, 2);
      expect(s.error, isNotNull);
      expect(s.loading, isFalse);

      api.fail = null;
      api.feed = const [];
      await n.refresh();
      s = c.read(chaptersProvider('e1'));
      expect(s.chapters.length, 2);
      expect(s.loading, isFalse);
    });
  });
}
