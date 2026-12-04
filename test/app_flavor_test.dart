import 'package:flutter_test/flutter_test.dart';

import 'package:panel/app_flavor.dart';

void main() {
  test('default build is the unchanged sideload flavor', () {
    expect(AppFlavor.isPlay, isFalse);
    expect(AppFlavor.isSideload, isTrue);
  });

  test('flavor gates are mutually exclusive', () {
    expect(AppFlavor.isSideload, isNot(AppFlavor.isPlay));
  });
}
