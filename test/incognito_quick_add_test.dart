import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Incognito has no Quick Add: the Incognito tab's cards and rows carry no
/// "add to library" button, and the Discover sheet of an Incognito
/// extension's title doesn't offer "Quick add" either (it would copy the
/// title into the main list). These read the source, like version_test.dart.
void main() {
  final screen = File('lib/screens/incognito_screen.dart').readAsStringSync();
  final sheet = File('lib/widgets/add_title_sheet.dart').readAsStringSync();
  final browser =
      File('lib/screens/discover_source_browser.dart').readAsStringSync();

  test('Incognito tab has no Quick Add button or helper', () {
    expect(screen, isNot(contains('_QuickAdd')));
    expect(screen, isNot(contains('quickAddEntry')));
    expect(screen, isNot(contains('Add to library')));
  });

  test('no quickAddEntry copy-to-library helper is left', () {
    expect(sheet, isNot(contains('quickAddEntry')));
  });

  test('"Quick add" is only offered when the source is not Incognito', () {
    final at = browser.indexOf("label: const Text('Quick add')");
    expect(at, greaterThan(0));
    // The button sits inside an `if (!incognito) ...[` just above it.
    final guard = browser.lastIndexOf('if (!incognito) ...[', at);
    expect(guard, greaterThan(0));
    expect(at - guard, lessThan(600));
  });
}
