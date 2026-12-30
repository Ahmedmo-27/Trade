import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'item_details.dart';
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
  ListingStore(this.client, this.userId);

  final SupabaseClient client;
  @override
  final String userId;

  // A session refresh builds a new store, which must not reload the listings.
  @override
  bool operator ==(Object other) =>
      other is ListingStore && other.client == client && other.userId == userId;

  @override
  int get hashCode => Object.hash(client, userId);

  void _checkSession() {
    if (userId.isNotEmpty && client.auth.currentUser?.id != userId) {
      throw StateError('Account changed');
    }
  }

  @override
  Future<List<Listing>> load() async {
    _checkSession();
    const pageSize = 250;
    final listings = <Listing>[];
    while (true) {
      final rows = await client
          .from('app_listings')
          .select()
          .order('created_at')
          .order('id')
          .range(listings.length, listings.length + pageSize - 1)
          .timeout(const Duration(seconds: 15));
      _checkSession();
      listings.addAll(rows.map(Listing.fromJson));
      if (rows.length < pageSize) return listings;
    }
  }

  @override
  Future<void> publish(ListingDraft draft) async {
    _checkSession();
    await client
        .from('app_listings')
        .insert(draft.toJson())
        .timeout(const Duration(seconds: 15));
  }

  @override
  Future<void> edit(Listing row, ListingDraft draft) async {
    _checkSession();
    // Matching the version stops an old screen overwriting a newer change.
    await client.from('app_listings').update(draft.toJson())
        .eq('owner_id', userId).eq('id', row.id)
        .eq('version', row.version).eq('status', 'active')
        .select('id').single().timeout(const Duration(seconds: 15));
  }

  @override
  Future<void> withdraw(Listing row) async {
    _checkSession();
    await client.from('app_listings').update({'status': 'withdrawn'})
        .eq('owner_id', userId).eq('id', row.id)
        .eq('version', row.version).eq('status', 'active')
        .select('id').single().timeout(const Duration(seconds: 15));
  }

  // shortcut: a photo stays in R2 if its listing is never saved or drops it,
  // add a cleanup job if storage grows.
  @override
  Future<String> uploadPhoto(Uint8List bytes) async {
    _checkSession();
    final response = await http
        .post(
          Uri.parse(photosUrl),
          headers: {
            'Authorization': 'Bearer ${client.auth.currentSession?.accessToken}',
            'apikey': const String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
          },
          body: bytes,
        )
        .timeout(const Duration(seconds: 60));
    if (response.statusCode != 201) {
      throw StateError('Photo upload failed: ${response.statusCode}');
    }
    return (jsonDecode(response.body) as Map<String, dynamic>)['key'] as String;
  }
}
