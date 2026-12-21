// Boutons « − » et « + » du zoom (21/12/2026).
import 'package:flutter_test/flutter_test.dart';
import 'package:voxliso/zoom_steps.dart';

void main() {
  group('Zoom : boutons plus et moins', () {
    test('un demi-zoom à chaque appui, sur les multiples de 0,5', () {
      expect(nextZoom(1, 1, 8, 1), 1.5);
      expect(nextZoom(1.5, 1, 8, 1), 2);
      expect(nextZoom(2, 1, 8, -1), 1.5);
      // Réglé avec la barre entre deux crans : le cran suivant.
      expect(nextZoom(1.25, 1, 8, 1), 1.5);
      expect(nextZoom(1.25, 1, 8, -1), 1);
      expect(nextZoom(1.75, 1, 8, -1), 1.5);
    });
    test('bornés au zoom du téléphone', () {
      expect(nextZoom(8, 1, 8, 1), 8);
      expect(nextZoom(7.75, 1, 8, 1), 8);
      expect(nextZoom(1, 1, 8, -1), 1);
      expect(nextZoom(1, 1, 1, 1), 1); // pas de zoom
      expect(nextZoom(0.6, 0.6, 5, -1), 0.6);
      expect(nextZoom(0.6, 0.6, 5, 1), 1);
    });
    test('valeur affichée et lue', () {
      expect(zoomLabel(1), '×1');
      expect(zoomLabel(1.5), '×1,5');
      expect(zoomLabel(2.25), '×2,25');
      expect(zoomLabel(3.0), '×3');
    });
  });
}
