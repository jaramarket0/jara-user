import 'package:flutter_test/flutter_test.dart';
import 'package:jara_market/services/osm_geocoding_service.dart';

/// The address a pin produces must be usable as the saved address line.
/// Without this, pinning on the map saved an EMPTY address and the checkout
/// page had nothing to display.
void main() {
  OsmPlace place({String road = '', String houseNumber = '',
      String suburb = '', String city = '', String state = '',
      String displayName = ''}) =>
      OsmPlace(
        latitude: 5.03,
        longitude: 7.91,
        displayName: displayName,
        road: road,
        houseNumber: houseNumber,
        suburb: suburb,
        city: city,
        state: state,
      );

  test('a street-level pin yields a usable line', () {
    final p = place(houseNumber: '12', road: 'Nepa Line', city: 'Uyo',
        state: 'Akwa Ibom');
    expect(p.title, '12 Nepa Line');
    expect(p.subtitle, contains('Uyo'));
    expect('${p.title}, ${p.subtitle}'.trim().isNotEmpty, isTrue);
  });

  test('a pin with no road still yields a line from the display name', () {
    final p = place(displayName: 'Nepa Line, Uyo, Akwa Ibom State, Nigeria',
        city: 'Uyo', state: 'Akwa Ibom');
    expect(p.title, 'Nepa Line');
    expect(p.title.isNotEmpty, isTrue);
  });

  test('subtitle does not repeat the same name twice', () {
    // Nominatim routinely puts the same name in city and suburb.
    final p = place(suburb: 'Uyo', city: 'Uyo', state: 'Akwa Ibom');
    expect(p.subtitle, 'Uyo, Akwa Ibom');
  });
}
