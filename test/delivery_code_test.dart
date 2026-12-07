import 'package:flutter_test/flutter_test.dart';
import 'package:jara_market/screens/orders_screen/models/order_model.dart';

/// The handover code only earns its place on screen while a rider is
/// actually at the door. These pin down when it appears.
void main() {
  OrderData order(Map<String, dynamic> extra) => OrderData.fromJson({
        'id': 1,
        'reference': 'ORD-1',
        'total': '5000',
        'status': 'pending',
        'created_at': '2026-12-07T10:00:00Z',
        'items': const [],
        ...extra,
      });

  test('code is parsed when the server sends it', () {
    final o = order({'status': 'in_transit', 'delivery_code': '4821',
                     'rider_name': 'Emeka Okafor'});
    expect(o.deliveryCode, '4821');
    expect(o.riderName, 'Emeka Okafor');
    expect(o.isOutForDelivery, isTrue);
  });

  test('nothing shows before the order sets off', () {
    // The server withholds it until in_transit, so the field is absent.
    final o = order({'status': 'completed'});
    expect(o.deliveryCode, isNull);
    expect(o.isOutForDelivery, isFalse);
  });

  test('a code without in_transit does not trigger the block', () {
    final o = order({'status': 'received', 'delivery_code': '4821'});
    expect(o.isOutForDelivery, isFalse);
  });

  test('an empty code is treated as no code', () {
    final o = order({'status': 'in_transit', 'delivery_code': ''});
    expect(o.isOutForDelivery, isFalse);
  });
}
