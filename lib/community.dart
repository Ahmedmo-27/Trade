import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api.dart';
import 'listing.dart';
import 'proposals/proposal_repository.dart';

/// Someone to report or block, and where the user met them: a listing or a
/// proposal, never both. [name] is for menus until the real name is known, such
/// as "Trader 2", and [label] is for the blocked list.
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

/// What signed-in traders see about each other.
class TraderProfile {
  const TraderProfile({this.name, this.photo, this.reports = 0});

  factory TraderProfile.fromJson(Map<String, dynamic> json) => TraderProfile(
        name: json['name'] as String?,
        photo: json['photo'] as String?,
        reports: json['reports'] as int,
      );

  final String? name;

  /// A storage key. See [photoUrl].
  final String? photo;

  /// How many people reported this trader, reviewed or not.
  final int reports;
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

  Future<TraderProfile> trader(String userId);

  /// Only the active ones.
  Future<List<Listing>> listingsOf(String userId);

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

final traderProvider =
    FutureProvider.autoDispose.family<TraderProfile, (Community, String)>(
  (ref, key) => key.$1.trader(key.$2),
  retry: _noRetry,
);

final traderListingsProvider =
    FutureProvider.autoDispose.family<List<Listing>, (Community, String)>(
  (ref, key) => key.$1.listingsOf(key.$2),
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

final messagesProvider =
    StreamProvider.autoDispose.family<List<ChatMessage>, (Community, String)>(
  (ref, chat) => chat.$1.messages(chat.$2),
  retry: _noRetry,
);

class ApiCommunity implements Community {
  ApiCommunity(this._api, this.userId);

  /// How often an open chat looks for new messages.
  static const _chatInterval = Duration(seconds: 3);

  /// The proposal whose chat just got a message from this phone.
  static final _sent = StreamController<String>.broadcast();

  final Api _api;
  @override
  final String userId;

  // A profile change builds a new one, which must not restart an open chat.
  @override
  bool operator ==(Object other) =>
      other is ApiCommunity && other._api == _api && other.userId == userId;

  @override
  int get hashCode => Object.hash(_api, userId);

  bool get _isGuest => userId.isEmpty;

  Future<List<Map<String, dynamic>>> _rows(String path) async =>
      (await _api.call('GET', path) as List).cast<Map<String, dynamic>>();

  /// Keeps the messages that the database wrote for the user.
  Future<void> _post(String path, Map<String, Object?> body) async {
    try {
      await _api.call('POST', path, body: body);
    } on ApiException catch (error) {
      if (error.isForUser) throw ProposalException(error.message);
      rethrow;
    }
  }

  @override
  Future<Set<String>> favorites() async {
    if (_isGuest) return {};
    return {
      for (final row in await _rows('/favorites')) row['listing_id'] as String
    };
  }

  @override
  Future<void> setFavorite(String listingId, bool saved) =>
      _api.call(saved ? 'PUT' : 'DELETE', '/favorites/$listingId');

  @override
  Future<Map<String, String>> blocked() async => {
        for (final row in await _rows('/blocks'))
          row['blocked_id'] as String: row['label'] as String,
      };

  @override
  Future<void> block(Subject subject) =>
      _post('/blocks', {'other': subject.userId, 'label': subject.label});

  @override
  Future<void> unblock(String userId) => _api.call('DELETE', '/blocks/$userId');

  @override
  Future<void> report(Subject subject, String reason, String details) =>
      _post('/reports', {
        'other': subject.userId,
        'reason': reason,
        'details': details,
        'about_listing': subject.listingId,
        'about_proposal': subject.proposalId,
      });

  @override
  Future<TraderProfile> trader(String userId) async => TraderProfile.fromJson(
      await _api.call('GET', '/traders/$userId') as Map<String, dynamic>);

  @override
  Future<List<Listing>> listingsOf(String userId) async =>
      (await _rows('/traders/$userId/listings')).map(Listing.fromJson).toList();

  @override
  Future<bool> isAdmin() async =>
      (await _api.call('GET', '/admin') as Map<String, dynamic>)['admin']
          as bool;

  @override
  Future<List<Report>> reports() async =>
      (await _rows('/reports')).map(Report.fromJson).toList();

  @override
  Future<void> review(String reportId, {required bool removeListing}) =>
      _post('/reports/$reportId/review', {'remove_listing': removeListing});

  // shortcut: asks every few seconds, use a WebSocket if chats get busy.
  @override
  Stream<List<ChatMessage>> messages(String proposalId) {
    late final StreamController<List<ChatMessage>> chat;
    Timer? timer;
    StreamSubscription<String>? sent;
    int? newest;
    var loaded = false, busy = false, again = false;

    Future<void> load() async {
      if (busy) {
        again = true;
        return;
      }
      busy = true;
      try {
        final messages = (await _rows('/proposals/$proposalId/messages'))
            .map(ChatMessage.fromJson)
            .toList();
        if (chat.isClosed) return;
        // Messages never change, so the newest one tells whether any are new.
        if (!loaded || messages.firstOrNull?.id != newest) chat.add(messages);
        loaded = true;
        newest = messages.firstOrNull?.id;
      } catch (error, stack) {
        // Once a chat is on screen, one lost connection must not replace it.
        if (!loaded && !chat.isClosed) chat.addError(error, stack);
      } finally {
        busy = false;
      }
      if (again && !chat.isClosed) {
        again = false;
        await load();
      }
    }

    chat = StreamController(
      onListen: () {
        timer = Timer.periodic(_chatInterval, (_) => load());
        sent =
            _sent.stream.where((id) => id == proposalId).listen((_) => load());
        load();
      },
      onCancel: () {
        timer?.cancel();
        sent?.cancel();
        chat.close();
      },
    );
    return chat.stream;
  }

  @override
  Future<void> send(String proposalId, String body) async {
    try {
      await _api.call('POST', '/proposals/$proposalId/messages',
          body: {'body': body});
    } on ApiException catch (error) {
      // Row Level Security: the trade closed, or one of them blocked the other.
      if (error.code == '42501') {
        throw const ProposalException("You can't send messages in this trade.");
      }
      rethrow;
    }
    _sent.add(proposalId);
  }
}
