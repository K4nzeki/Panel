import 'package:flutter_test/flutter_test.dart';
import 'package:panel/models/reader.dart';

ChapterInfo _ch(double? n, [String name = 'Oneshot']) =>
    ChapterInfo(key: 'k', name: name, number: n);

void main() {
  group('ChapterInfo.progressLabel', () {
    test('whole number chapter', () {
      expect(_ch(12).progressLabel(4, 20), 'Ch. 12 4/20 20%');
    });

    test('fractional chapter keeps the decimal', () {
      expect(_ch(12.5).progressLabel(1, 3), 'Ch. 12.5 1/3 33%');
    });

    test('no number falls back to the name', () {
      expect(_ch(null).progressLabel(2, 2), 'Oneshot 2/2 100%');
    });

    test('empty chapter does not divide by zero', () {
      expect(_ch(1).progressLabel(0, 0), 'Ch. 1 0/0 0%');
    });
  });
}
