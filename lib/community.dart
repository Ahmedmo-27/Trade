import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'listing.dart';
import 'proposals/proposal_repository.dart';

/// Someone to report or block, and where the user met them: a listing or a
/// proposal, never both. Traders have no public names, so [name] is for menus,
/// such as "Trader 2", and [label] for the blocked list.
typedef Subject = ({
  String userId,
  String name,
  String label,
  String? listingId,
  String? proposalId,
});

class ChatMessage {
  const ChatMessage(this.id, this.senderId, this.body, this.sentAt);

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
        json['id'] as int,
        json['sender_id'] as String,
        json['body'] as String,
        DateTime.parse(json['created_at'] as String),
      );

  final int id;
  final String senderId;
  final String body;
  final DateTime sentAt;
}

class Report {
  const Report({
    required this.id,
    required this.reporterId,
    required this.reportedId,
    required this.item,
    required this.reason,
    required this.details,
    this.proposalId,
    this.listing,
  });

  factory Report.fromJson(Map<String, dynamic> json) => Report(
        id: json['id'] as String,
        reporterId: json['reporter_id'] as String,
        reportedId: json['reported_id'] as String,
        item: json['item'] as String,
        reason: json['reason'] as String,
        details: json['details'] as String,
        proposalId: json['proposal_id'] as String?,
        listing: switch (json['listing']) {
          final Map<String, dynamic> row => Listing.fromJson(row),
          _ => null,
        },
      );

  final String id;
  final String reporterId;
  final String reportedId;
  final String item;
  final String reason;
  final String details;

  /// Set when the report came from a chat.
  final String? proposalId;

  /// Null for a chat, or when the listing is no longer active.
  final Listing? listing;
}

/// Favorites, blocking, reports and chat.
abstract interface class Community {
  /// Empty for a guest.
  String get userId;

  /// Listing IDs.
  Future<Set<String>> favorites();
  Future<void> setFavorite(String listingId, bool saved);

  /// Labels by user ID.
  Future<Map<String, String>> blocked();
  Future<void> block(Subject subject);
  Future<void> unblock(String userId);

  Future<void> report(Subject subject, String reason, String details);

  Future<bool> isAdmin();

  /// The open reports, oldest first. Empty unless the user is an admin.
  Future<List<Report>> reports();
  Future<void> review(String reportId, {required bool removeListing});

  /// Newest first, and again after each new message.
  Stream<List<ChatMessage>> messages(String proposalId);
  Future<void> send(String proposalId, String body);
}

// The screens have their own retry, so Riverpod must not retry as well.
Duration? _noRetry(int _, Object __) => null;

final blockedProvider =
    FutureProvider.autoDispose.family<Map<String, String>, Community>(
  (ref, community) => community.blocked(),
  retry: _noRetry,
);

final isAdminProvider = FutureProvider.autoDispose.family<bool, Community>(
  (ref, community) => community.isAdmin(),
  retry: _noRetry,
);

final reportsProvider =
    FutureProvider.autoDispose.family<List<Report>, Community>(
  (ref, community) => community.reports(),
  retry: _noRetry,
);

final messagesProvider = StreamProvider.autoDispose
    .family<List<ChatMessage>, (Community, String)>(
  (ref, chat) => chat.$1.messages(chat.$2),
  retry: _noRetry,
);

class SupabaseCommunity implements Community {
  SupabaseCommunity(this._client, this.userId);

  static const _timeout = Duration(seconds: 15);

  final SupabaseClient _client;
  @override
  final String userId;

  // A session refresh builds a new one, which must not restart an open chat.
  @override
  bool operator ==(Object other) =>
      other is SupabaseCommunity &&
      other._client == _client &&
      other.userId == userId;

  @override
  int get hashCode => Object.hash(_client, userId);

  bool get _isGuest => userId.isEmpty;

  /// Runs a database function and keeps the messages it wrote for the user.
  Future<void> _call(String function, Map<String, Object?> params) async {
    try {
      await _client.rpc(function, params: params).timeout(_timeout);
    } on PostgrestException catch (error) {
      if (error.code?.startsWith('PT') == true) {
        throw ProposalException(error.message);
      }
      rethrow;
    }
  }

  @override
  Future<Set<String>> favorites() async {
    if (_isGuest) return {};
    final rows = await _client
        .from('favorites')
        .select('listing_id')
        .timeout(_timeout);
    return {for (final row in rows) row['listing_id'] as String};
  }

  @override
  Future<void> setFavorite(String listingId, bool saved) async {
    final table = _client.from('favorites');
    if (saved) {
      await table.upsert({'listing_id': listingId},
          ignoreDuplicates: true).timeout(_timeout);
    } else {
      await table.delete().eq('listing_id', listingId).timeout(_timeout);
    }
  }

  @override
  Future<Map<String, String>> blocked() async {
    final rows = await _client
        .from('blocked_users')
        .select('blocked_id, label')
        .order('created_at')
        .timeout(_timeout);
    return {
      for (final row in rows)
        row['blocked_id'] as String: row['label'] as String,
    };
  }

  @override
  Future<void> block(Subject subject) => _call(
      'block_trader', {'other': subject.userId, 'label': subject.label});

  @override
  Future<void> unblock(String userId) => _client
      .from('blocked_users')
      .delete()
      .eq('blocked_id', userId)
      .timeout(_timeout);

  @override
  Future<void> report(Subject subject, String reason, String details) =>
      _call('report_trader', {
        'other': subject.userId,
        'reason': reason,
        'details': details,
        'about_listing': subject.listingId,
        'about_proposal': subject.proposalId,
      });

  @override
  Future<bool> isAdmin() async =>
      await _client.rpc('is_admin').timeout(_timeout) as bool;

  @override
  Future<List<Report>> reports() async {
    final rows = await _client
        .from('reports')
        .select('*, listing:app_listings(*)')
        .eq('status', 'open')
        .order('created_at', ascending: true)
        .timeout(_timeout);
    return rows.map(Report.fromJson).toList();
  }

  @override
  Future<void> review(String reportId, {required bool removeListing}) => _call(
      'review_report',
      {'report_id': reportId, 'remove_listing': removeListing});

  // shortcut: only the latest 200 messages, add paging if chats grow longer.
  @override
  Stream<List<ChatMessage>> messages(String proposalId) => _client
      .from('messages')
      .stream(primaryKey: ['id'])
      .eq('proposal_id', proposalId)
      .order('id', ascending: false)
      .limit(200)
      .map((rows) => rows.map(ChatMessage.fromJson).toList());

  @override
  Future<void> send(String proposalId, String body) async {
    try {
      await _client.from('messages').insert(
          {'proposal_id': proposalId, 'body': body}).timeout(_timeout);
    } on PostgrestException catch (error) {
      // Row Level Security: the trade closed, or one of them blocked the other.
      if (error.code == '42501') {
        throw const ProposalException(
            "You can't send messages in this trade.");
      }
      rethrow;
    }
  }
}
