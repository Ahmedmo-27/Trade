import '../item_details.dart';

/// `pending` until every trader accepts (`agreed`), one declines (`declined`),
/// or a listing changes first (`expired`). Only `pending` can change.
enum ProposalStatus { pending, agreed, declined, expired }

/// The creator starts as `accepted`. Nobody can change a decision.
enum Decision { pending, accepted, declined }

/// One trader, in trade order: each gives [item] to the next, the last to the
/// first.
class TradeParticipant {
  const TradeParticipant({
    required this.userId,
    required this.listingId,
    required this.listingVersion,
    required this.item,
    this.name,
    this.details = const ItemDetails(),
    this.decision = Decision.pending,
    this.receivedAt,
  });

  factory TradeParticipant.fromJson(Map<String, dynamic> json) =>
      TradeParticipant(
        userId: json['user_id'] as String,
        listingId: json['listing_id'] as String,
        listingVersion: json['listing_version'] as int,
        item: json['item'] as String,
        details: ItemDetails.fromJson(
            json['details'] as Map<String, dynamic>? ?? const {}),
        decision: Decision.values.byName(json['decision'] as String),
        receivedAt: DateTime.tryParse(json['received_at'] as String? ?? ''),
      );

  final String userId;
  final String listingId;
  final int listingVersion;
  final String item;

  /// Null until the schema has display names (KAN-36).
  final String? name;

  /// The item as it was when the trade was proposed.
  final ItemDetails details;
  final Decision decision;

  /// When this trader confirmed getting the item they were promised.
  final DateTime? receivedAt;
}

/// Shared only between traders who agreed a trade.
class TraderContact {
  const TraderContact({required this.name, required this.phone});

  final String name;
  final String phone;
}

class Proposal {
  const Proposal({
    required this.id,
    required this.creatorId,
    required this.status,
    required this.participants,
    this.statusReason,
  });

  factory Proposal.fromJson(Map<String, dynamic> json) => Proposal(
        id: json['id'] as String,
        creatorId: json['creator_id'] as String,
        status: ProposalStatus.values.byName(json['status'] as String),
        statusReason: json['status_reason'] as String?,
        participants: [
          for (final row in json['participants'] as List)
            TradeParticipant.fromJson(row as Map<String, dynamic>),
        ],
      );

  final String id;
  final String creatorId;
  final ProposalStatus status;
  final String? statusReason;
  final List<TradeParticipant> participants;

  /// Agreed, and every trader has their item. The database keeps `agreed`.
  bool get isCompleted =>
      status == ProposalStatus.agreed &&
      participants.every((p) => p.receivedAt != null);

  bool needsReceiptFrom(String userId) =>
      status == ProposalStatus.agreed &&
      participants.any((p) => p.userId == userId && p.receivedAt == null);

  bool needsResponseFrom(String userId) =>
      status == ProposalStatus.pending &&
      participants
          .any((p) => p.userId == userId && p.decision == Decision.pending);
}
