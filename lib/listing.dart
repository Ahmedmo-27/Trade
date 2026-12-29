import 'proposals/proposal.dart';

String itemKey(String value) =>
    value.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

class Listing {
  const Listing(this.id, this.owner, this.have, this.want, this.version, this.status);

  /// Reads a database row and rejects invalid data.
  factory Listing.fromJson(Map<String, dynamic> row) {
    String text(String column) {
      final value = row[column];
      if (value is! String || value.trim().isEmpty) {
        throw FormatException('Listing $column is empty');
      }
      return value;
    }

    final have = text('have');
    final want = text('want');
    if (itemKey(have) == itemKey(want)) {
      throw const FormatException('Listing have and want must differ');
    }
    final version = row['version'];
    if (version is! int || version < 1) {
      throw const FormatException('Invalid listing version');
    }
    return Listing(
      text('id'), text('owner_id'), have, want,
      version, text('status'),
    );
  }

  /// The columns this model holds. Timestamps stay in the database.
  Map<String, dynamic> toJson() => {
        'id': id,
        'owner_id': owner,
        'have': have,
        'want': want,
        'version': version,
        'status': status,
      };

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
