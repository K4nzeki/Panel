import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:panel/services/downloads.dart';

void main() {
  const incognitoSources = {'ext.hidden'};

  test('private titles and Incognito-extension titles are Incognito downloads', () {
    expect(isIncognitoDownload('incognito:abc', 'md', incognitoSources), isTrue);
    expect(isIncognitoDownload('x1', 'ext.hidden', incognitoSources), isTrue);
    expect(isIncognitoDownload('x1', 'md', incognitoSources), isFalse);
    expect(isIncognitoDownload('x1', 'md', const {}), isFalse);
  });

  test('Delete all downloads keeps Incognito ones', () {
    final src = File('lib/state/downloads.dart').readAsStringSync();
    final fn = src.substring(src.indexOf('Future<void> deleteAll()'));
    expect(fn.substring(0, fn.indexOf('Future<void> _run()')),
        contains('isIncognitoDownload'));
    expect(fn, isNot(contains('DownloadStore.deleteAll()')));
  });

  test('Incognito screens do not show downloaded chapters', () {
    final chapters = File('lib/screens/chapters_screen.dart').readAsStringSync();
    expect(chapters, contains('!inIncognito && dl.find(entry.id, chapter.key)'));
    expect(chapters, contains('!inIncognito &&\n        ref.watch(downloadsProvider.select((s) => s.forEntry'));
    final reader = File('lib/screens/reader_screen.dart').readAsStringSync();
    expect(reader, contains('final downloaded = !incognito &&'));
    expect(reader, contains("_fromDownload && !incognito"));
  });
}
