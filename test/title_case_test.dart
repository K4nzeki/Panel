import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:panel/utils/title_case.dart';

void main() {
  test('first letter of every word is uppercase', () {
    expect(titleCase('my favorite sci-fi series'), 'My Favorite Sci-Fi Series');
    expect(titleCase('  one  piece'), '  One  Piece');
    expect(titleCase("don't stop"), "Don't Stop");
    expect(titleCase('ONE PIECE jojo'), 'ONE PIECE Jojo');
    expect(titleCase('élan vital'), 'Élan Vital');
    expect(titleCase(''), '');
  });

  test('manual add and main rename use it; Incognito and untouched text do not', () {
    final add = File('lib/widgets/add_title_sheet.dart').readAsStringSync();
    expect(add, contains('typed == widget.initialTitle.trim() ? typed : titleCase(typed)'));
    final sheet = File('lib/widgets/entry_sheet.dart').readAsStringSync();
    expect(sheet, contains('e.isPrivate ? t.trim() : titleCase(t.trim())'));
    final inc = File('lib/screens/incognito_screen.dart').readAsStringSync();
    expect(inc, isNot(contains('titleCase')));
    final browser =
        File('lib/screens/discover_source_browser.dart').readAsStringSync();
    expect(browser, isNot(contains('titleCase'))); // source titles stay as given
  });
}
