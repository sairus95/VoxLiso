// Traduction en temps réel (29/12/2026 : « essaie de coller aux sous-titres
// avec une traduction en temps réel ») : course entre le traducteur en ligne et
// celui du téléphone.
import 'package:flutter_test/flutter_test.dart';
import 'package:voxliso/translator.dart';

Future<List<String>?> after(int ms, List<String>? v) => Future.delayed(Duration(milliseconds: ms), () => v);

void main() {
  group('Traduction en temps réel', () {
    const wait = Duration(milliseconds: 150);
    test('en ligne à temps : sa traduction (plus naturelle)', () async {
      final r = await raceTranslations(online: after(40, ['en ligne']), local: after(5, ['téléphone']), onlineWait: wait);
      expect(r!.$1, ['en ligne']);
      expect(r.$2, isTrue);
    });
    test('en ligne trop lente : celle du téléphone, sans l\'attendre', () async {
      final sw = Stopwatch()..start();
      final r = await raceTranslations(online: after(3000, ['en ligne']), local: after(5, ['téléphone']), onlineWait: wait);
      expect(r!.$1, ['téléphone']);
      expect(r.$2, isFalse);
      expect(sw.elapsedMilliseconds, lessThan(1500));
    });
    test('téléphone en échec : la réponse en ligne, même en retard', () async {
      final r = await raceTranslations(online: after(400, ['en ligne']), local: after(5, null), onlineWait: wait);
      expect(r!.$1, ['en ligne']);
    });
    test('en ligne en échec ou en erreur : le téléphone', () async {
      expect((await raceTranslations(online: after(5, null), local: after(60, ['téléphone']), onlineWait: wait))!.$1,
          ['téléphone']);
      expect(
          (await raceTranslations(
                  online: Future<List<String>?>.error(Exception('réseau')), local: after(20, ['téléphone']), onlineWait: wait))!
              .$1,
          ['téléphone']);
    });
    test('sans traducteur du téléphone : la réponse en ligne est attendue', () async {
      final r = await raceTranslations(online: after(400, ['en ligne']), onlineWait: wait);
      expect(r!.$1, ['en ligne']);
    });
    test('aucun traducteur : rien', () async {
      expect(await raceTranslations(online: after(5, null), local: after(5, null), onlineWait: wait), isNull);
      expect(await raceTranslations(), isNull);
    });
  });
}
