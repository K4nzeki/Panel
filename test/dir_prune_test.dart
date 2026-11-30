import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:panel/utils/dir_prune.dart';

void main() {
  late Directory dir;
  final now = DateTime.now();

  File make(String name, {int bytes = 10, required int minutesAgo}) {
    final f = File('${dir.path}/$name')..writeAsBytesSync(List.filled(bytes, 1));
    f.setLastModifiedSync(now.subtract(Duration(minutes: minutesAgo)));
    return f;
  }

  setUp(() => dir = Directory.systemTemp.createTempSync('prune'));
  tearDown(() => dir.deleteSync(recursive: true));

  List<String> names() =>
      dir.listSync().map((e) => e.uri.pathSegments.where((s) => s.isNotEmpty).last).toList()..sort();

  test('maxCount drops the oldest first', () async {
    make('a', minutesAgo: 30);
    make('b', minutesAgo: 20);
    make('c', minutesAgo: 10);
    expect(await pruneDir(dir, maxCount: 2), ['a']);
    expect(names(), ['b', 'c']);
  });

  test('maxBytes drops the oldest until it fits', () async {
    make('a', bytes: 60, minutesAgo: 30);
    make('b', bytes: 60, minutesAgo: 20);
    make('c', bytes: 60, minutesAgo: 10);
    await pruneDir(dir, maxBytes: 100);
    expect(names(), ['c']);
  });

  test('maxAge drops old files; keep is never touched or counted', () async {
    make('index', minutesAgo: 999 * 60);
    make('old', minutesAgo: 3 * 24 * 60);
    make('fresh', minutesAgo: 1);
    await pruneDir(dir, maxAge: const Duration(days: 1), keep: (n) => n == 'index');
    expect(names(), ['fresh', 'index']);
  });

  test('folders go too, with what is inside', () async {
    Directory('${dir.path}/session').createSync();
    File('${dir.path}/session/p1').writeAsBytesSync([1]);
    expect(await pruneDir(dir, maxCount: 0), ['session']);
    expect(names(), isEmpty);
  });

  test('a missing folder is fine', () async {
    expect(await pruneDir(Directory('${dir.path}/nope'), maxCount: 1), isEmpty);
  });
}
