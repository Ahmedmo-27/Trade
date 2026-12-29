import 'package:flutter_test/flutter_test.dart';
import 'package:trade/listing.dart';

import 'fixtures/listing_fixtures.dart';

void main() {
  Map<String, dynamic> row() => {
        'id': 'l1',
        'owner_id': 'user-1',
        'have': 'Gaming Laptop',
        'want': 'Camera',
        'version': 2,
        'status': 'active',
      };

  test('round-trips a database row', () {
    expect(Listing.fromJson(row()).toJson(), row());
  });

  test('rejects missing, malformed and nonpositive versions', () {
    for (final value in [null, '1', 0, -1]) {
      expect(
        () => Listing.fromJson(row()..['version'] = value),
        throwsFormatException,
      );
    }
  });

  test('rejects empty fields', () {
    for (final column in ['id', 'owner_id', 'have', 'want', 'status']) {
      expect(
        () => Listing.fromJson(row()..[column] = '  '),
        throwsFormatException,
        reason: column,
      );
    }
  });

  test('rejects identical normalized Have and Want', () {
    expect(
      () => Listing.fromJson(row()..['want'] = ' gaming   LAPTOP '),
      throwsFormatException,
    );
  });

  test('fixtures give a direct, a three-way and no match', () {
    expect(findTrades(directFixture, 'user-1').single, hasLength(2));
    expect(findTrades(threeWayFixture, 'user-3').single, hasLength(3));
    for (final listing in noMatchFixture) {
      expect(findTrades(noMatchFixture, listing.owner), isEmpty);
    }
  });

  test('fixtures use distinct user IDs', () {
    final all = [...directFixture, ...threeWayFixture, ...noMatchFixture];
    expect(all.map((l) => l.owner).toSet(), hasLength(all.length));
  });
}
