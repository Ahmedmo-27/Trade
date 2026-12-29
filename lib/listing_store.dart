import 'package:supabase_flutter/supabase_flutter.dart';

import 'listing.dart';

abstract interface class Listings {
  String get userId;
  Future<List<Listing>> load();
  Future<void> publish(String have, String want);
  Future<void> edit(Listing row, String have, String want);
  Future<void> withdraw(Listing row);
}

class ListingStore implements Listings {
  ListingStore(this.client, this.userId);

  final SupabaseClient client;
  @override
  final String userId;

  void _checkSession() {
    if (client.auth.currentUser?.id != userId) {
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
  Future<void> publish(String have, String want) async {
    _checkSession();
    await client
        .from('app_listings')
        .insert({'have': have, 'want': want})
        .timeout(const Duration(seconds: 15));
  }

  @override
  Future<void> edit(Listing row, String have, String want) async {
    _checkSession();
    // Matching the version stops an old screen overwriting a newer change.
    await client.from('app_listings').update({'have': have, 'want': want})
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
}
