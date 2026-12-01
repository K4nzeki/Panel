import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:panel/models/entry.dart';
import 'package:panel/models/release_prediction.dart';
import 'package:panel/services/smart_update.dart';
import 'package:panel/state/reader.dart' show privateEntryPrefix;

final _now = DateTime.utc(2026, 12, 1, 12);
DateTime _ago(num days) =>
    _now.subtract(Duration(minutes: (days * 24 * 60).round()));

/// Weekly releases, newest [lastDaysAgo] days ago.
List<DateTime> _weekly(int n, {double lastDaysAgo = 2}) =>
    [for (var i = n - 1; i >= 0; i--) _ago(lastDaysAgo + i * 7)];

Entry _e({
  String id = 'incognito:abc',
  EntryStatus status = EntryStatus.reading,
  List<DateTime> dates = const [],
  DateTime? checked,
}) =>
    Entry(
      id: id,
      title: 'T',
      type: EntryType.manga,
      status: status,
      releaseDates: dates,
      latestCheckedAt: checked,
    );

void main() {
  group('predictNextRelease', () {
    test('0 or 1 dates: nothing to go on', () {
      expect(predictNextRelease([], now: _now), isNull);
      expect(predictNextRelease([_ago(3)], now: _now), isNull);
    });

    test('same-day batch drops count once', () {
      final batch = [_ago(3), _ago(3.1), _ago(3.2)];
      expect(predictNextRelease(batch, now: _now), isNull);
    });

    test('two days: one gap, shown as approximate', () {
      final p = predictNextRelease([_ago(9), _ago(2)], now: _now)!;
      expect(p.interval, const Duration(days: 7));
      expect(p.gaps, 1);
      expect(p.approximate, isTrue);
    });

    test('weekly rhythm: next is last + 7 days', () {
      final p = predictNextRelease(_weekly(6), now: _now)!;
      expect(p.interval, const Duration(days: 7));
      expect(p.nextAt, _ago(2).add(const Duration(days: 7)));
      expect(p.irregular, isFalse);
      expect(p.approximate, isFalse);
      expect(p.due, isFalse);
    });

    test('order and repeats do not matter', () {
      final d = _weekly(5);
      final a = predictNextRelease(d, now: _now)!;
      final b = predictNextRelease([...d.reversed, ...d], now: _now)!;
      expect(b.nextAt, a.nextAt);
    });

    test('one long break does not drag the rhythm (median)', () {
      final d = [
        ..._weekly(6, lastDaysAgo: 2),
        _ago(2 + 5 * 7 + 40), // break before the run
      ];
      final p = predictNextRelease(d, now: _now)!;
      expect(p.interval, const Duration(days: 7));
      expect(p.irregular, isTrue);
    });

    test('due once the predicted date has passed', () {
      final p = predictNextRelease(_weekly(5, lastDaysAgo: 9), now: _now)!;
      expect(p.due, isTrue);
      expect(nextChapterLabel(p, now: _now), 'New chapter due');
    });

    test('long silence is a hiatus: no prediction', () {
      expect(predictNextRelease(_weekly(5, lastDaysAgo: 60), now: _now), isNull);
    });

    test('future dates are ignored', () {
      final d = [..._weekly(4), _now.add(const Duration(days: 30))];
      expect(predictNextRelease(d, now: _now)!.interval, const Duration(days: 7));
    });

    test('very slow series (over 90 days) gives no prediction', () {
      expect(predictNextRelease([_ago(200), _ago(60)], now: _now), isNull);
    });

    test('labels', () {
      final p = predictNextRelease(_weekly(6, lastDaysAgo: 4), now: _now)!;
      expect(nextChapterLabel(p, now: _now), 'Next chapter 3d');
      expect(nextChapterLabel(null), isNull);
    });
  });

  group('mergeReleaseDates', () {
    test('merges, de-duplicates and keeps the newest 24', () {
      final many = [for (var i = 0; i < 40; i++) _ago(i)];
      final out = mergeReleaseDates(many.sublist(0, 10), many);
      expect(out, hasLength(maxReleaseDates));
      expect(out.last, _ago(0));
      expect(out.first.isBefore(out.last), isTrue);
    });

    test('no source dates but a newer chapter: records "seen now"', () {
      final out = mergeReleaseDates([], [],
          latest: 12, previousLatest: 11, now: _now);
      expect(out, [_now]);
    });

    test('no dates and no new chapter: nothing invented', () {
      expect(mergeReleaseDates([], [], latest: 11, previousLatest: 11), isEmpty);
      expect(mergeReleaseDates([], [], latest: 11), isEmpty);
    });
  });

  group('Entry storage', () {
    test('release dates survive a save and load', () {
      final e = _e(dates: _weekly(4));
      final back = Entry.fromJson(e.toJson());
      expect(back.releaseDates, e.releaseDates);
      expect(back.nextRelease(now: _now)?.nextAt, e.nextRelease(now: _now)?.nextAt);
    });

    test('entries saved before this existed still load', () {
      final j = _e().toJson()..remove('release_dates');
      expect(Entry.fromJson(j).releaseDates, isEmpty);
      j['release_dates'] = 'junk';
      expect(Entry.fromJson(j).releaseDates, isEmpty);
      j['release_dates'] = [1, 'x', null, 2];
      expect(Entry.fromJson(j).releaseDates, hasLength(2));
    });

    test('private ids match the Incognito prefix', () {
      expect(_e(id: '${privateEntryPrefix}x').isPrivate, isTrue);
      expect(_e(id: '123').isPrivate, isFalse);
    });
  });

  group('Smart Update only runs for Reading + Incognito', () {
    final dates = _weekly(5, lastDaysAgo: 8); // due: predicted date passed

    test('Reading Incognito, never checked: due', () {
      expect(smartCheckDue(_e(), now: _now), isTrue);
    });

    test('not Reading: never', () {
      for (final s in [
        EntryStatus.toRead,
        EntryStatus.finished,
        EntryStatus.dropped,
        EntryStatus.cancelled,
      ]) {
        expect(smartCheckDue(_e(status: s, dates: dates), now: _now), isFalse,
            reason: s.label);
      }
    });

    test('not Incognito: never, even Reading and long overdue', () {
      expect(smartCheckDue(_e(id: '42', dates: dates), now: _now), isFalse);
      expect(isSmartUpdateActive(_e(id: '42')), isFalse);
    });

    test('before the predicted date: only a safety check every 3 days', () {
      final d = _weekly(5, lastDaysAgo: 1); // next in ~6 days
      expect(smartCheckDue(_e(dates: d, checked: _ago(1)), now: _now), isFalse);
      expect(smartCheckDue(_e(dates: d, checked: _ago(3.5)), now: _now), isTrue);
    });

    test('window open: every 6 hours', () {
      expect(smartCheckDue(_e(dates: dates, checked: _ago(0.1)), now: _now),
          isFalse);
      expect(smartCheckDue(_e(dates: dates, checked: _ago(0.3)), now: _now),
          isTrue);
    });

    test('no rhythm yet: every 12 hours; hiatus: every 3 days', () {
      expect(smartCheckDue(_e(checked: _ago(0.3)), now: _now), isFalse);
      expect(smartCheckDue(_e(checked: _ago(0.6)), now: _now), isTrue);
      final hiatus = _weekly(5, lastDaysAgo: 90);
      expect(smartCheckDue(_e(dates: hiatus, checked: _ago(1)), now: _now), isFalse);
      expect(smartCheckDue(_e(dates: hiatus, checked: _ago(4)), now: _now), isTrue);
    });

    test('queue skips non-active titles, longest-waiting first, capped', () {
      final q = smartCheckQueue([
        _e(id: 'incognito:a', checked: _ago(5)),
        _e(id: 'incognito:b', checked: _ago(9)),
        _e(id: 'incognito:c', status: EntryStatus.finished),
        _e(id: 'main'),
      ], now: _now, max: 5);
      expect([for (final e in q) e.id], ['incognito:b', 'incognito:a']);
      expect(
          smartCheckQueue([for (var i = 0; i < 9; i++) _e(id: 'incognito:$i')],
              now: _now, max: 3),
          hasLength(3));
    });

    test('the main-list checker and background job never see Incognito', () {
      final checker = File('lib/services/update_checker.dart').readAsStringSync();
      expect(checker, contains('!e.isPrivate'));
      final bg = File('lib/services/background.dart').readAsStringSync();
      expect(bg, isNot(contains('smart_update')));
      expect(bg, isNot(contains('privateEntries')));
    });
  });

  group('manual Set total is gone', () {
    test('no control, field or label for typing a total', () {
      final sheet = File('lib/widgets/entry_sheet.dart').readAsStringSync();
      final add = File('lib/widgets/add_title_sheet.dart').readAsStringSync();
      expect(sheet, isNot(contains('Set total')));
      expect(sheet, isNot(contains('Total chapters')));
      expect(sheet, isNot(contains("'total_chapters'")));
      expect(add, isNot(contains('Total (optional)')));
      expect(add, isNot(contains('_total')));
    });

    test('progress still uses the fetched count and the newest chapter', () {
      final e = Entry(
        id: '1',
        title: 'T',
        type: EntryType.manga,
        status: EntryStatus.reading,
        chapter: 5,
        latestChapter: 20,
      );
      expect(e.knownChapters, 20);
      expect(e.progress, 0.25);
    });
  });
}
