import '../item_details.dart';

/// `pending` until every trader accepts (`agreed`), one declines (`declined`),
/// or a listing changes first (`expired`). Only `pending` can change.
enum ProposalStatus { pending, agreed, declined, expired }

/// The creator starts as `accepted`. Only a request
/// for cash reopens a decision: the creator must then answer the new amount.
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

  /// Null from the server. The screens read names from traderProvider.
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

  /// The profile's name fields. Keeps the current split if the name is the
  /// same, because "Mary Ann Smith" does not say where the last name starts.
  Map<String, String> nameFields(Map<String, dynamic>? current) {
    if (name == '${current?['first_name']} ${current?['last_name']}') return {};
    final [first, ...rest] = name.trim().split(RegExp(r'\s+'));
    return {'first_name': first, 'last_name': rest.join(' ')};
  }
}

class Proposal {
  const Proposal({
    required this.id,
    required this.creatorId,
    required this.status,
    required this.participants,
    this.statusReason,
    this.cash = 0,
  });

  factory Proposal.fromJson(Map<String, dynamic> json) => Proposal(
        id: json['id'] as String,
        creatorId: json['creator_id'] as String,
        status: ProposalStatus.values.byName(json['status'] as String),
        statusReason: json['status_reason'] as String?,
        cash: json['cash'] as int? ?? 0,
        participants: [
          for (final row in json['participants'] as List)
            TradeParticipant.fromJson(row as Map<String, dynamic>),
        ],
      );

  final String id;
  final String creatorId;
  final ProposalStatus status;
  final String? statusReason;

  /// EGP the creator pays on top of their item. Only in two-person trades.
  final int cash;
  final List<TradeParticipant> participants;

  /// Agreed, and every trader has their item. The database keeps `agreed`.
  bool get isCompleted =>
      status == ProposalStatus.agreed &&
      participants.every((p) => p.receivedAt != null);

  /// The other trader set the amount, and the creator has yet to answer.
  bool get cashRequested => cash > 0 && needsResponseFrom(creatorId);

  bool canRequestCash(String userId) =>
      participants.length == 2 &&
      userId != creatorId &&
      needsResponseFrom(userId);

  bool needsReceiptFrom(String userId) =>
      status == ProposalStatus.agreed &&
      participants.any((p) => p.userId == userId && p.receivedAt == null);

  bool needsResponseFrom(String userId) =>
      status == ProposalStatus.pending &&
      participants
          .any((p) => p.userId == userId && p.decision == Decision.pending);
}
