// Run explicitly against a fresh, disposable local database. See docs/kan-49.md.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trade/listing.dart';
import 'package:trade/listing_store.dart';
import 'package:trade/proposals/proposal.dart';
import 'package:trade/proposals/supabase_proposal_repository.dart';

void main() {
  test('KAN-49 verifies live matches for every participant after refresh',
      () async {
    final env = Platform.environment;
    final url = env['SUPABASE_URL'] ?? '';
    final key = env['SUPABASE_PUBLISHABLE_KEY'] ?? '';
    final password = env['TRADE_TEST_PASSWORD'] ?? '';
    if (!RegExp(r'^http://127\.0\.0\.1:[0-9]+$').hasMatch(url) ||
        key.isEmpty ||
        password.isEmpty) {
      throw StateError(
          'Use a disposable local Supabase and the test environment in docs/kan-49.md.');
    }

    final run = DateTime.now().microsecondsSinceEpoch;
    final stores = <String, ListingStore>{};
    final offers = <String, Listing>{};
    final names = <String, String>{};

    Future<void> seed(String name, String have, String want) async {
      final client = SupabaseClient(url, key,
          authOptions: AuthClientOptions(pkceAsyncStorage: _MemoryStorage()));
      addTearDown(client.dispose);
      final result = await client.auth.signUp(
        email: 'trade-$run-$name@example.com',
        password: password,
      );
      final id = result.session!.user.id;
      final store = ListingStore(client, id);
      if (stores.isEmpty && (await store.load()).isNotEmpty) {
        throw StateError('Start with an empty local test database.');
      }
      await store.publish(have, want);
      final row = (await store.load()).singleWhere((row) => row.owner == id);
      expect(row.have, have);
      expect(row.want, want);
      expect(row.status, 'active');
      stores[name] = store;
      offers[name] = row;
      names[id] = name;
    }

    await seed('Ahmed', 'PlayStation', 'Camera');
    await seed('Mohamed', 'Laptop', 'PlayStation');
    await seed('Sara', 'Camera', 'Laptop');
    await seed('Dina', 'Camera', 'PlayStation');
    await seed('Mona', 'Book', 'Headset');
    await seed('Omar', 'Headset', 'Book');
    await seed('Noor', 'Pen', 'Bag');
    expect(names, hasLength(7));

    // Each path starts with the signed-in user. The last giver gives back to them.
    final expected = <String, List<String>>{
      'Ahmed': ['Ahmed Mohamed Sara', 'Ahmed Dina'],
      'Mohamed': ['Mohamed Sara Ahmed'],
      'Sara': ['Sara Ahmed Mohamed'],
      'Dina': ['Dina Ahmed'],
      'Mona': ['Mona Omar'],
      'Omar': ['Omar Mona'],
      'Noor': [],
    };

    Future<void> checkAll(String phase) async {
      for (final name in stores.keys) {
        final store = stores[name]!;
        final rows = await store.load();
        final trades = findTrades(rows, store.userId);
        final paths = <String>[];
        for (final trade in trades) {
          final path = <String>[];
          for (final participant in trade) {
            final owner = names[participant.userId]!;
            final original = offers[owner]!;
            expect(participant.listingId, original.id);
            expect(participant.listingVersion, original.version);
            expect(participant.item, original.have);
            path.add(owner);
          }
          paths.add(path.join(' '));
        }
        // Ignore ordering between cards, but keep giver order and duplicate counts.
        expect(paths, unorderedEquals(expected[name]!), reason: '$phase $name');
        stdout.writeln(
            '$phase | $name | ${paths.isEmpty ? "-" : paths.join(" / ")}');
      }
    }

    Future<void> checkStatus(String name, String status) async {
      final original = offers[name]!;
      final rows = await stores[name]!.load();
      final row = rows.singleWhere((row) => row.id == original.id);
      expect(row.status, status);
      expect(row.version, original.version + 1);
    }

    await checkAll('Initial');
    await checkAll('Refresh');

    await stores['Dina']!.withdraw(offers['Dina']!);
    await checkStatus('Dina', 'withdrawn');
    expected['Ahmed'] = ['Ahmed Mohamed Sara'];
    expected['Dina'] = [];
    await checkAll('Withdrawn');

    final mona = stores['Mona']!;
    final pair = findTrades(await mona.load(), mona.userId).single;
    final proposal = await SupabaseProposalRepository(mona.client).create(
      [for (final person in pair) person.listingId],
      [for (final person in pair) person.listingVersion],
    );
    expect(proposal.status, ProposalStatus.pending);
    final omar = SupabaseProposalRepository(stores['Omar']!.client);
    final accepted = await omar.respond(proposal.id, accept: true);
    expect(accepted.status, ProposalStatus.agreed);
    await checkStatus('Mona', 'committed');
    await checkStatus('Omar', 'committed');
    expected['Mona'] = [];
    expected['Omar'] = [];
    await checkAll('Committed');
  });
}

// Each disposable client has its own temporary sign-up storage.
class _MemoryStorage extends GotrueAsyncStorage {
  final values = <String, String>{};

  @override
  Future<String?> getItem({required String key}) async => values[key];

  @override
  Future<void> setItem({required String key, required String value}) async {
    values[key] = value;
  }

  @override
  Future<void> removeItem({required String key}) async {
    values.remove(key);
  }
}
