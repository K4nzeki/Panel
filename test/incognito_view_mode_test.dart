import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:panel/state/privacy.dart';
import 'package:panel/state/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A fresh container over the same stored prefs = an app restart.
Future<ProviderContainer> _launch() async {
  final prefs = await SharedPreferences.getInstance();
  return ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
}

void main() {
  test('Incognito opens in list view by default', () async {
    SharedPreferences.setMockInitialValues({});
    final c = await _launch();
    addTearDown(c.dispose);
    expect(c.read(incognitoGridProvider), isFalse);
  });

  test('grid view survives an app restart; switching back is remembered too',
      () async {
    SharedPreferences.setMockInitialValues({});
    var c = await _launch();
    await c.read(incognitoGridProvider.notifier).set(true);
    expect(c.read(incognitoGridProvider), isTrue);
    c.dispose();

    c = await _launch();
    expect(c.read(incognitoGridProvider), isTrue);
    await c.read(incognitoGridProvider.notifier).set(false);
    c.dispose();

    c = await _launch();
    addTearDown(c.dispose);
    expect(c.read(incognitoGridProvider), isFalse);
  });

  test('only the layout flag is stored', () async {
    SharedPreferences.setMockInitialValues({});
    final c = await _launch();
    addTearDown(c.dispose);
    await c.read(incognitoGridProvider.notifier).set(true);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {'incognito_grid_v1'});
  });
}
