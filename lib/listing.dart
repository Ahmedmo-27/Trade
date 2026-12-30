import 'item_details.dart';
import 'proposals/proposal.dart';

String itemKey(String value) =>
    value.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

/// For example "Any camera, Like new or better".
String _summary(String want, ItemCondition? minimum) => switch (minimum) {
      null || ItemCondition.fair => want,
      ItemCondition.brandNew => '$want, New only',
      _ => '$want, ${minimum.label} or better',
    };

/// What a trader fills in, before the database adds an ID, owner and version.
class ListingDraft {
  const ListingDraft({
    required this.have,
    required this.details,
    required this.wantCategory,
    this.wantItem,
    this.minCondition,
  });

  final String have;
  final ItemDetails details;
  final String wantCategory;
  final String? wantItem;
  final ItemCondition? minCondition;

  /// Always readable text, because older app builds only know `have` and `want`.
  String get want => wantItem ?? itemCategories[wantCategory]!.any;

  String get wantSummary => _summary(want, minCondition);

  Map<String, dynamic> toJson() => {
        'have': have,
        'want': want,
        ...details.toJson(),
        'want_category': wantCategory,
        'want_item': wantItem,
        'want_min_condition': minCondition?.code,
      };
}

class Listing {
  const Listing(
    this.id,
    this.owner,
    this.have,
    this.want,
    this.version,
    this.status, {
    this.details = const ItemDetails(),
    this.wantCategory,
    this.wantItem,
    this.minCondition,
    this.createdAt,
  });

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
      text('id'),
      text('owner_id'),
      have,
      want,
      version,
      text('status'),
      details: ItemDetails.fromJson(row),
      wantCategory: row['want_category'] as String?,
      wantItem: row['want_item'] as String?,
      minCondition: ItemCondition.parse(row['want_min_condition']),
      createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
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
        ...details.toJson(),
        'want_category': wantCategory,
        'want_item': wantItem,
        'want_min_condition': minCondition?.code,
      };

  final String id, owner, have, want, status;
  final int version;
  final ItemDetails details;

  /// Null on listings that only have the [want] text.
  final String? wantCategory;
  final String? wantItem;
  final ItemCondition? minCondition;

  /// Set by the database, so drafts have none.
  final DateTime? createdAt;

  String get wantSummary => _summary(want, minCondition);

  TradeParticipant get participant => TradeParticipant(
        userId: owner,
        listingId: id,
        listingVersion: version,
        item: have,
        details: details,
      );
}

/// One possible handoff. Keep both listings since an owner can list several items.
class Transfer {
  const Transfer._({required this.from, required this.to});

  final Listing from;
  final Listing to;

  String get giver => from.owner;
  String get receiver => to.owner;
  String get listingId => from.id;
  int get version => from.version;
  String get item => from.have;
}

/// Must match private.listing_fits in the listing specs migration.
/// test/fixtures/match_cases.json checks both.
bool _fits(Listing giver, Listing receiver) {
  final offered = itemKey(giver.have);
  if (offered.isEmpty) return false;
  if (receiver.wantCategory == null) return offered == itemKey(receiver.want);
  if (giver.details.category != receiver.wantCategory) return false;

  final wanted = receiver.wantItem;
  if (wanted != null &&
      !offered.split(' ').toSet().containsAll(itemKey(wanted).split(' '))) {
    return false;
  }
  final minimum = receiver.minCondition;
  final condition = giver.details.condition;
  return minimum == null ||
      (condition != null && condition.index >= minimum.index);
}

Transfer? _transferBetween(Listing giver, Listing receiver) {
  if (giver.status != 'active' || receiver.status != 'active') {
    return null;
  }
  if (giver.owner == receiver.owner) {
    return null;
  }

  if (!_fits(giver, receiver)) {
    return null;
  }
  return Transfer._(from: giver, to: receiver);
}

/// All outgoing edges for one listing, even if there is no return path.
List<Transfer> transfersFrom(Listing giver, List<Listing> candidates) {
  final List<Transfer> transfers = [];
  for (final receiver in candidates) {
    final transfer = _transferBetween(giver, receiver);
    if (transfer != null) {
      transfers.add(transfer);
    }
  }
  return transfers;
}

Set<String> _places(Listing row) => {
      for (final place in [row.details.area, row.details.destination].nonNulls)
        itemKey(place),
    };

/// Whether the owners share a place, now or where they are going. A listing
/// from before places existed can meet anyone.
bool _canMeet(Listing a, Listing b) {
  final here = _places(a);
  final there = _places(b);
  return here.isEmpty || there.isEmpty || here.any(there.contains);
}

/// The different places in order. They are typed by hand, so "maadi" and
/// "Maadi" are one choice, spelled as in the last of them.
List<String> listedPlaces(Iterable<String?> places) => {
      for (final place in places.nonNulls) itemKey(place): place.trim(),
    }.values.toList()
      ..sort();

// Keep one row per ID before filtering, so a withdrawal beats an older offer.
List<Listing> _latestListings(List<Listing> listings) {
  final Map<String, Listing> latest = {};
  for (final row in listings) {
    final previous = latest[row.id];
    if (previous == null || row.version > previous.version) {
      latest[row.id] = row;
    }
  }
  return latest.values.toList();
}

/// Each trade starts at my listing and follows the direction items move.
/// [myPlaces] are where I can meet besides the places on my listings.
List<List<TradeParticipant>> findTrades(List<Listing> listings, String me,
    {List<String> myPlaces = const []}) {
  final reachable = myPlaces.map(itemKey).toSet();
  bool iCanReach(Listing mine, Listing other) =>
      mine.owner == me && _places(other).any(reachable.contains);
  bool canMeet(Listing a, Listing b) =>
      _canMeet(a, b) || iCanReach(a, b) || iCanReach(b, a);

  final mine = <Listing>[];
  // Requests by category, and older ones by their exact text.
  final byCategory = <String, List<Listing>>{};
  final byText = <String, List<Listing>>{};
  for (final row in _latestListings(listings)) {
    if (row.status != 'active') continue;
    if (row.owner == me) {
      mine.add(row);
    } else {
      final category = row.wantCategory;
      if (category == null) {
        (byText[itemKey(row.want)] ??= []).add(row);
      } else {
        (byCategory[category] ??= []).add(row);
      }
    }
  }

  List<Transfer> outgoing(Listing giver) => transfersFrom(giver, [
        ...?byText[itemKey(giver.have)],
        ...?byCategory[giver.details.category],
      ]).where((transfer) => canMeet(giver, transfer.to)).toList();

  // Only the first listing belongs to me. Each ordered ID path therefore
  // has one starting point, even when several owners list the same item.
  final List<List<TradeParticipant>> trades = [];
  for (final first in mine) {
    for (final firstStep in outgoing(first)) {
      final second = firstStep.to;
      if (_transferBetween(second, first) != null) {
        trades.add([first.participant, second.participant]);
      }
      for (final secondStep in outgoing(second)) {
        final third = secondStep.to;
        if (_transferBetween(third, first) != null && canMeet(third, first)) {
          trades
              .add([first.participant, second.participant, third.participant]);
        }
      }
    }
  }
  return trades;
}

/// The active listings that pass every filter, in their given order. A null
/// filter accepts everything.
List<Listing> searchListings(
  List<Listing> rows, {
  String query = '',
  String? group,
  String? category,
  ItemCondition? condition,
  String? area,

  /// Keeps listings whose owner wants one of these.
  List<Listing>? wantedFrom,
}) {
  final words = itemKey(query).split(' ');
  bool matches(Listing row) {
    final details = row.details;
    final rowGroup = itemCategories[details.category]?.group;
    if (row.status != 'active' ||
        (group != null && rowGroup != group) ||
        (category != null && details.category != category) ||
        (condition != null && details.condition != condition) ||
        (area != null && itemKey(details.area ?? '') != itemKey(area)) ||
        (wantedFrom != null &&
            !wantedFrom.any((mine) => transfersFrom(mine, [row]).isNotEmpty))) {
      return false;
    }
    // Leaves out the wanted text: a search finds what people offer.
    final text = itemKey([
      row.have,
      details.category,
      rowGroup,
      details.area,
      details.description,
      ...details.specs.values,
    ].nonNulls.join(' '));
    return words.every(text.contains);
  }

  return rows.where(matches).toList();
}
