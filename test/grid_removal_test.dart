import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Grid views can't remove titles; list view can. Read from the source,
/// like version_test.dart, because the screens need a lot of app state.
void main() {
  final sheet = File('lib/widgets/entry_sheet.dart').readAsStringSync();
  final card = File('lib/widgets/entry_card.dart').readAsStringSync();
  final list = File('lib/screens/list_screen.dart').readAsStringSync();
  final incognito = File('lib/screens/incognito_screen.dart').readAsStringSync();

  test('the title sheet only has Delete when removal is allowed', () {
    expect(sheet, contains('{bool allowRemove = true}'));
    final at = sheet.indexOf("label: const Text('Delete from list')");
    expect(at, greaterThan(0));
    expect(sheet.lastIndexOf('if (allowRemove) ...[', at), greaterThan(0));
  });

  test('grid card and the list screen\'s random pick pass allowRemove off', () {
    expect(card, contains('showEntrySheet(context, entry.id, allowRemove: false)'));
    expect(list, contains('allowRemove: !query.grid'));
  });

  test('list rows still swipe to delete and open the full sheet', () {
    expect(card, contains('onDismissed: (_) => deleteWithUndo(context, ref, entry)'));
    expect(card, contains(': () => showEntrySheet(context, entry.id),'));
  });

  test('Incognito: tap opens the series menu, long-press starts selecting', () {
    expect('showIncognitoSeriesMenu(context, entry)'.allMatches(incognito).length,
        2); // grid card + list row
    expect('onLongPress: sel.toggle'.allMatches(incognito).length, 2);
  });

  test('Incognito menu always offers Remove from list, no reading link', () {
    expect(incognito, isNot(contains('allowRemove')));
    expect(incognito, isNot(contains('Switch to list view to remove')));
    expect(incognito, isNot(contains('Where you read it')));
    expect(incognito, isNot(contains('Add a reading link')));
    expect(incognito, isNot(contains('_IncognitoReadOnRow')));
    expect(incognito, contains("label: const Text('Remove from list')"));
    expect(incognito,
        contains('ref.read(privateEntriesProvider.notifier).remove(e.id)'));
    expect(incognito, contains('ref.listen<bool>(incognitoUnlockedProvider'));
  });

  test('main entry sheet still has its reading link row', () {
    expect(sheet, contains("SectionLabel('Where you read it')"));
  });
}
