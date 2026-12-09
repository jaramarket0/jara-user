import 'package:flutter_test/flutter_test.dart';
import 'package:jara_market/utils/place_matching.dart';

/// Stands in for the LgaData / StateData rows the backend returns: the
/// thing that matters is that a match yields the row's ID, because that is
/// what an address stores.
class Row {
  final int id;
  final String name;
  const Row(this.id, this.name);
}

void main() {
  // A real slice of Akwa Ibom, as the backend lists them.
  const lgas = [
    Row(11, 'Uyo'),
    Row(12, 'Eket'),
    Row(13, 'Ibiono Ibom'),
    Row(14, 'Ikot Ekpene'),
    Row(15, 'Oron'),
  ];
  const states = [
    Row(3, 'Akwa Ibom'),
    Row(4, 'Lagos'),
    Row(5, 'Cross River'),
  ];

  group('bareName strips administrative noise', () {
    test('drops the State suffix', () {
      expect(bareName('Akwa Ibom State'), 'akwa ibom');
    });

    test('drops Local Government Area', () {
      expect(bareName('Uyo Local Government Area'), 'uyo');
    });

    test('drops the LGA abbreviation', () {
      expect(bareName('Eket LGA'), 'eket');
    });

    test('drops Area Council', () {
      expect(bareName('Abuja Municipal Area Council'), 'abuja municipal');
    });

    test('collapses punctuation and whitespace', () {
      expect(bareName('  Ikot-Ekpene,  '), 'ikot ekpene');
    });
  });

  group('matchPlace resolves to the row id an address stores', () {
    test('exact name', () {
      expect(matchPlace(lgas, (r) => r.name, ['Uyo'])?.id, 11);
    });

    test('name carrying the LGA suffix', () {
      expect(matchPlace(lgas, (r) => r.name,
          ['Uyo Local Government Area'])?.id, 11);
    });

    test('state with the State suffix', () {
      expect(matchPlace(states, (r) => r.name, ['Akwa Ibom State'])?.id, 3);
    });

    test('case and spacing are irrelevant', () {
      expect(matchPlace(lgas, (r) => r.name, ['  IKOT   EKPENE '])?.id, 14);
    });

    test('falls through candidates until one matches', () {
      // The device geocoder gives a locality first; the LGA only appears
      // later in the address string.
      final match = matchPlace(lgas, (r) => r.name,
          ['Ewet Housing Estate', 'Uyo', 'Akwa Ibom']);
      expect(match?.id, 11);
    });

    test('an exact later candidate beats a loose earlier one', () {
      // "Ibom" would loosely match "Ibiono Ibom"; "Eket" is exact and must
      // win even though it is second.
      final match = matchPlace(lgas, (r) => r.name, ['Ibom', 'Eket']);
      expect(match?.id, 12, reason: 'exact match must outrank containment');
    });

    test('unknown place yields null rather than a wrong id', () {
      expect(matchPlace(lgas, (r) => r.name, ['Nowhere At All']), isNull);
    });

    test('empty and blank candidates are ignored', () {
      expect(matchPlace(lgas, (r) => r.name, ['', '   ']), isNull);
    });

    test('very short fragments do not guess', () {
      // "Or" must not claim "Oron" -- two letters match far too much.
      expect(matchPlace(lgas, (r) => r.name, ['Or']), isNull);
    });

    test('empty reference list is safe', () {
      expect(matchPlace(<Row>[], (r) => r.name, ['Uyo']), isNull);
    });
  });
}
