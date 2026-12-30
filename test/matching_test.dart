import 'package:flutter_test/flutter_test.dart';
import 'package:trade/item_details.dart';
import 'package:trade/listing.dart';

void main() {
  const ahmed = Listing('1', 'A', 'PlayStation', 'Camera', 3, 'active');
  const mohamed = Listing('2', 'B', 'Laptop', 'PlayStation', 2, 'active');
  const sara = Listing('3', 'C', 'Camera', 'Laptop', 1, 'active');
  const partner = Listing('4', 'D', 'Camera', 'PlayStation', 1, 'active');

  test('a direct swap appears once from either side despite duplicate rows',
      () {
    final rows = [partner, ahmed, partner, ahmed];
    final fromA = findTrades(rows, 'A');
    final fromD = findTrades(rows, 'D');
    expect(fromA, hasLength(1));
    expect(fromD, hasLength(1));
    expect(fromA.single.map((p) => p.listingId), ['1', '4']);
    expect(fromD.single.map((p) => p.listingId), ['4', '1']);
  });

  test('one cycle per viewer with the viewer first and giver order intact', () {
    final rows = [sara, mohamed, ahmed, mohamed, sara, ahmed];
    final fromA = findTrades(rows, 'A').single;
    final fromB = findTrades(rows, 'B').single;
    final fromC = findTrades(rows, 'C').single;
    expect(fromA.map((p) => p.listingId), ['1', '2', '3']);
    expect(fromB.map((p) => p.listingId), ['2', '3', '1']);
    expect(fromC.map((p) => p.listingId), ['3', '1', '2']);
    expect(fromB.map((p) => p.listingVersion), [2, 1, 3]);
    expect(fromB.map((p) => p.item), ['Laptop', 'Camera', 'PlayStation']);
  });

  test('distinct listing IDs keep every valid combination for the same owners',
      () {
    const otherA = Listing('5', 'A', 'PlayStation', 'Camera', 1, 'active');
    const otherB = Listing('6', 'B', 'Laptop', 'PlayStation', 1, 'active');
    final trades = findTrades([ahmed, otherA, mohamed, otherB, sara], 'A');
    expect(trades.map((trade) => trade.map((p) => p.listingId)), [
      ['1', '2', '3'],
      ['1', '6', '3'],
      ['5', '2', '3'],
      ['5', '6', '3'],
    ]);
  });

  test('the last transfer must close the exact starting listing', () {
    const otherA = Listing('5', 'A', 'Book', 'Camera', 1, 'active');
    const open = Listing('6', 'A', 'PlayStation', 'Phone', 1, 'active');
    expect(findTrades([open, mohamed, sara, otherA], 'A'), isEmpty);
    expect(
        findTrades([otherA, ahmed, mohamed, sara], 'A').single.first.listingId,
        '1');
  });

  test('reject repeated owners and cycles unrelated to the viewer', () {
    const alsoB = Listing('5', 'B', 'Camera', 'Laptop', 1, 'active');
    const unrelated = Listing('6', 'X', 'Pen', 'Book', 1, 'active');
    expect(findTrades([ahmed, mohamed, alsoB], 'A'), isEmpty);
    expect(
        findTrades([ahmed, mohamed, sara, partner, unrelated], 'X'), isEmpty);
  });

  test('a newer version supersedes an older row in either input order', () {
    const newer = Listing('1', 'A', 'PlayStation', 'Camera', 4, 'active');
    const closed = Listing('4', 'D', 'Camera', 'PlayStation', 2, 'withdrawn');
    final match = findTrades([newer, ahmed, partner], 'A').single;
    expect(match.first.listingVersion, 4);
    expect(findTrades([ahmed, partner, closed], 'A'), isEmpty);
    expect(findTrades([ahmed, closed, partner], 'A'), isEmpty);
  });

  Listing at(Listing row, String? area, [String? destination]) =>
      Listing(row.id, row.owner, row.have, row.want, row.version, row.status,
          details: ItemDetails(area: area, destination: destination));

  test('a direct swap needs a place in common, now or later', () {
    for (final (mine, theirs, meets) in [
      (('Maadi', null), ('Maadi', null), true),
      (('Maadi', 'Dokki'), ('Dokki', null), true),
      (('Maadi', null), ('Dokki', 'Maadi'), true),
      (('Maadi', 'Zamalek'), ('Dokki', 'Zamalek'), true),
      (('Nasr City', null), (' nasr  city ', null), true),
      (('Maadi', null), (null, null), true),
      (('Maadi', 'Zamalek'), ('Dokki', 'Haram'), false),
    ]) {
      final rows = [
        at(ahmed, mine.$1, mine.$2),
        at(partner, theirs.$1, theirs.$2),
      ];
      for (final viewer in ['A', 'D']) {
        expect(findTrades(rows, viewer), hasLength(meets ? 1 : 0),
            reason: '$mine and $theirs for $viewer');
      }
    }
  });

  test('places on my profile only extend where I can meet', () {
    final a = at(ahmed, 'Maadi');
    final d = at(partner, 'Dokki');
    expect(findTrades([a, d], 'A'), isEmpty);
    expect(findTrades([a, d], 'A', myPlaces: ['Giza', ' dokki ']), hasLength(1));
    expect(findTrades([a, d], 'A', myPlaces: ['Giza']), isEmpty);
    // Ahmed can reach both, but Mohamed and Sara still cannot meet.
    expect(
        findTrades([a, at(mohamed, 'Dokki'), at(sara, 'Giza')], 'A',
            myPlaces: ['Dokki', 'Giza']),
        isEmpty);
    expect(
        findTrades([a, at(mohamed, 'Dokki'), at(sara, 'Dokki')], 'A',
            myPlaces: ['Dokki']),
        hasLength(1));
  });

  test('every pair in a loop must be able to meet', () {
    // Ahmed meets both, and Mohamed only meets Sara once she goes to Dokki.
    final a = at(ahmed, 'Maadi', 'Dokki');
    final b = at(mohamed, 'Dokki');
    for (final viewer in ['A', 'B', 'C']) {
      expect(findTrades([a, b, at(sara, 'Maadi')], viewer), isEmpty);
      expect(
          findTrades([a, b, at(sara, 'Maadi', 'Dokki')], viewer), hasLength(1));
    }
  });
}
