import 'proposals/proposal.dart';

String itemKey(String value) =>
    value.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

class Listing {
  const Listing(this.id, this.owner, this.have, this.want, this.version, this.status);

  factory Listing.fromJson(Map<String, dynamic> row) => Listing(
        row['id'], row['owner_id'], row['have'], row['want'],
        row['version'], row['status'],
      );

  final String id, owner, have, want, status;
  final int version;

  TradeParticipant get participant => TradeParticipant(
        userId: owner,
        listingId: id,
        listingVersion: version,
        item: have,
      );
}

// Each participant gives to the next. The final participant gives to me.
Iterable<List<TradeParticipant>> findTrades(List<Listing> listings, String me) sync* {
  final mine = <Listing>[];
  final recipients = <String, List<Listing>>{};
  for (final row in listings) {
    if (row.status != 'active') continue;
    if (row.owner == me) {
      mine.add(row);
    } else {
      recipients.putIfAbsent(itemKey(row.want), () => []).add(row);
    }
  }

  List<Listing> receivers(Listing giver) =>
      recipients[itemKey(giver.have)] ?? const [];

  for (final first in mine) {
    final wanted = itemKey(first.want);
    for (final second in receivers(first)) {
      if (itemKey(second.have) == wanted) {
        yield [first.participant, second.participant];
      }
      for (final third in receivers(second)) {
        if (third.owner != second.owner && itemKey(third.have) == wanted) {
          yield [first.participant, second.participant, third.participant];
        }
      }
    }
  }
}
