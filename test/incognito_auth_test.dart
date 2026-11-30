import 'package:flutter_test/flutter_test.dart';
import 'package:panel/state/privacy.dart';

void main() {
  test('no platform auth (not Android): Incognito opens, not locked out',
      () async {
    expect(await BiometricAuth.canAuthenticate(), isFalse);
    expect((await BiometricAuth.authenticate()).unavailable, isTrue);
  });
}
