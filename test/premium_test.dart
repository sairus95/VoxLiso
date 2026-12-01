import 'package:flutter_test/flutter_test.dart';
import 'package:voxliso/premium.dart';

void main() {
  test('hors boutique (APK GitHub, tests) : VoxLiso Plus est débloqué', () async {
    expect(kStoreBuild, isFalse);
    await Premium.instance.init();
    expect(Premium.instance.unlocked, isTrue);
    for (final f in PlusFeature.values) {
      expect(Premium.instance.has(f), isTrue);
    }
  });

  test('repérage, lecture renforcée, historique et sous-titres en haut sont dans VoxLiso Plus', () {
    // Les bips pour cadrer la télé restent gratuits (application pour non-voyants).
    expect(PlusFeature.values.map((f) => f.name), isNot(contains('aimBeeps')));
    expect(
        PlusFeature.values,
        containsAll([
          PlusFeature.locator,
          PlusFeature.enhance,
          PlusFeature.history,
          PlusFeature.topSubtitles,
        ]));
    for (final f in PlusFeature.values) {
      expect(f.title, isNotEmpty);
      expect(f.description, isNotEmpty);
    }
  });
}
