import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:trade/item_details.dart';
import 'package:trade/listing.dart';

import 'fixtures/listing_fixtures.dart';

void main() {
  test('matching follows the rules shared with the database', () {
    final cases =
        jsonDecode(File('test/fixtures/match_cases.json').readAsStringSync());
    for (final c in cases as List) {
      Listing row(String id, Object? details) => Listing.fromJson({
            'id': id,
            'owner_id': id,
            'have': 'Something $id',
            'want': 'Something else',
            'version': 1,
            'status': 'active',
            ...details! as Map<String, dynamic>,
          });
      expect(
        transfersFrom(row('a', c['giver']), [row('b', c['receiver'])])
            .isNotEmpty,
        c['fits'],
        reason: c['name'] as String,
      );
    }
  });

  Map<String, dynamic> row() => {
        'id': 'l1',
        'owner_id': 'user-1',
        'have': 'Gaming Laptop',
        'want': 'Camera',
        'version': 2,
        'status': 'active',
        'category': 'Computers',
        'condition': 'like_new',
        'description': 'Two years old',
        'photos': ['user-1/a'],
        'area': 'Maadi',
        'destination': 'Dokki',
        'faults': '',
        'specs': {'Memory': '16GB'},
        'included': ['Charger'],
        'want_category': 'Cameras',
        'want_item': 'Camera',
        'want_min_condition': 'good',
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

  test('a category request and an exact text request can close one loop', () {
    const canon = Listing('1', 'A', 'Canon EOS R50', 'Laptop', 1, 'active',
        details: ItemDetails(
            category: 'Cameras', condition: ItemCondition.likeNew));
    const laptop = Listing('2', 'B', 'Laptop', 'Any camera', 1, 'active',
        wantCategory: 'Cameras', minCondition: ItemCondition.likeNew);
    final trade = findTrades(const [canon, laptop], 'A').single;
    expect(trade.map((p) => p.listingId), ['1', '2']);
    expect(trade.first.details.summary, 'Cameras · Like new');
    expect(findTrades(const [canon, laptop], 'B').single, hasLength(2));
  });

  test('fixtures use distinct user IDs', () {
    final all = [...directFixture, ...threeWayFixture, ...noMatchFixture];
    expect(all.map((l) => l.owner).toSet(), hasLength(all.length));
  });
}
