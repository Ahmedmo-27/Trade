import 'dart:async';

import 'package:trade/community.dart';
import 'package:trade/listing.dart';

class FakeCommunity implements Community {
  FakeCommunity([this.userId = 'ahmed']);

  @override
  final String userId;

  /// Thrown by the next writes when set.
  Object? error;
  void _write() {
    if (error case final error?) throw error;
  }

  Set<String> saved = {};
  Map<String, String> blockedLabels = {};
  final sentReports = <(Subject, String, String)>[];
  bool admin = false;
  List<Report> openReports = [];
  final reviews = <(String, bool)>[];
  final chat = StreamController<List<ChatMessage>>.broadcast();
  List<ChatMessage> history = [];

  @override
  Future<Set<String>> favorites() async => {...saved};

  @override
  Future<void> setFavorite(String listingId, bool saved) async {
    _write();
    saved ? this.saved.add(listingId) : this.saved.remove(listingId);
  }

  @override
  Future<Map<String, String>> blocked() async => {...blockedLabels};

  @override
  Future<void> block(Subject subject) async {
    _write();
    blockedLabels[subject.userId] = subject.label;
  }

  @override
  Future<void> unblock(String userId) async {
    _write();
    blockedLabels.remove(userId);
  }

  @override
  Future<void> report(Subject subject, String reason, String details) async {
    _write();
    sentReports.add((subject, reason, details));
  }

  /// A missing profile fails to load.
  Map<String, TraderProfile> profiles = {};
  List<Listing> traderListings = [];

  @override
  Future<TraderProfile> trader(String userId) async =>
      profiles[userId] ?? (throw StateError('offline'));

  @override
  Future<List<Listing>> listingsOf(String userId) async =>
      [...traderListings.where((row) => row.owner == userId)];

  @override
  Future<bool> isAdmin() async => admin;

  @override
  Future<List<Report>> reports() async => [...openReports];

  @override
  Future<void> review(String reportId, {required bool removeListing}) async {
    _write();
    reviews.add((reportId, removeListing));
    openReports.removeWhere((report) => report.id == reportId);
  }

  @override
  Stream<List<ChatMessage>> messages(String proposalId) async* {
    yield history;
    yield* chat.stream;
  }

  @override
  Future<void> send(String proposalId, String body) async {
    _write();
    history = [
      ChatMessage(history.length + 1, userId, body, DateTime.now()),
      ...history,
    ];
    chat.add(history);
  }
}
