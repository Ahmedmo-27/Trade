import 'package:flutter_test/flutter_test.dart';
import 'package:trade/listing.dart';

void main() {
  const mine = Listing('1', 'A', 'PlayStation', 'Camera', 3, 'active');
  const second = Listing('2', 'B', 'Laptop', ' PLAYSTATION ', 2, 'active');
  const third = Listing('3', 'C', 'Camera', 'Laptop', 1, 'active');
  const direct = Listing('4', 'D', 'Camera', 'PlayStation', 1, 'active');

  test('preview receives IDs and versions in server transfer order', () {
    final trades = findTrades([mine, third, second, direct], 'A').toList();
    expect(trades, hasLength(2));
    final cycle = trades.singleWhere((trade) => trade.length == 3);
    expect(cycle.map((p) => p.listingId), ['1', '2', '3']);
    expect(cycle.map((p) => p.listingVersion), [3, 2, 1]);
    expect(trades.singleWhere((trade) => trade.length == 2).last.userId, 'D');
  });

  test('unavailable listings and repeated traders cannot close a cycle', () {
    const repeated = Listing('5', 'B', 'Camera', 'Laptop', 1, 'active');
    const stale = Listing('6', 'C', 'Camera', 'Laptop', 2, 'withdrawn');
    const sold = Listing('7', 'D', 'Camera', 'PlayStation', 2, 'committed');
    expect(findTrades([mine, second, repeated, stale, sold], 'A'), isEmpty);
    expect(findTrades([mine, direct], 'outsider'), isEmpty);
  });

  test('normalization collapses extra spaces', () {
    expect(itemKey('  Gaming   Laptop '), 'gaming laptop');
  });
}
