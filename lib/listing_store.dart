import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api.dart';
import 'listing.dart';

abstract interface class Listings {
  /// Empty for a guest, who can only [load].
  String get userId;
  Future<List<Listing>> load();
  Future<void> publish(ListingDraft draft);
  Future<void> edit(Listing row, ListingDraft draft);
  Future<void> withdraw(Listing row);

  /// Stores a photo and returns its key for [ItemDetails.photos].
  Future<String> uploadPhoto(Uint8List bytes);
}

/// The listings from one store, shared by the Listings and Matches tabs.
/// The screen has its own Retry button, so Riverpod must not retry as well.
final listingsProvider =
    FutureProvider.autoDispose.family<List<Listing>, Listings>(
  (ref, store) => store.load(),
  retry: (_, __) => null,
);

class ListingStore implements Listings {
  ListingStore(this.api, this.userId);

  final Api api;
  @override
  final String userId;

  // A profile change builds a new store, which must not reload the listings.
  @override
  bool operator ==(Object other) =>
      other is ListingStore && other.api == api && other.userId == userId;

  @override
  int get hashCode => Object.hash(api, userId);

  void _checkSession() {
    if (userId.isNotEmpty && api.user?.id != userId) {
      throw StateError('Account changed');
    }
  }

  @override
  Future<List<Listing>> load() async {
    _checkSession();
    const pageSize = 250;
    final listings = <Listing>[];
    while (true) {
      final rows = await api.call(
          'GET', '/listings?offset=${listings.length}&limit=$pageSize') as List;
      _checkSession();
      listings.addAll(rows.cast<Map<String, dynamic>>().map(Listing.fromJson));
      if (rows.length < pageSize) return listings;
    }
  }

  @override
  Future<void> publish(ListingDraft draft) async {
    _checkSession();
    await api.call('POST', '/listings', body: draft.toJson());
  }

  // The version stops an old screen overwriting a newer change.
  @override
  Future<void> edit(Listing row, ListingDraft draft) async {
    _checkSession();
    await api.call('PATCH', '/listings/${row.id}?version=${row.version}',
        body: draft.toJson());
  }

  @override
  Future<void> withdraw(Listing row) async {
    _checkSession();
    await api.call('DELETE', '/listings/${row.id}?version=${row.version}');
  }

  // shortcut: a photo stays stored if its listing is never saved or drops it,
  // add a cleanup job if storage grows.
  @override
  Future<String> uploadPhoto(Uint8List bytes) async {
    _checkSession();
    final reply = await api.call('POST', '/photos',
        body: bytes, timeout: const Duration(seconds: 60));
    return (reply as Map<String, dynamic>)['key'] as String;
  }
}
