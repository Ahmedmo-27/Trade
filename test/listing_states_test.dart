import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;
import 'package:trade/listing.dart';
import 'package:trade/listing_store.dart';
import 'package:trade/market_screen.dart';
import 'package:trade/proposals/proposal_repository.dart';
import 'package:trade/proposals/supabase_proposal_repository.dart';

import 'listing_form_helper.dart';
import 'proposals/fake_proposal_repository.dart';

class FakeListings implements Listings {
  @override
  final String userId = 'ahmed';

  List<Listing> rows = [];

  /// Replaces the next loads, to simulate waiting or failure.
  Future<List<Listing>> Function()? onLoad;

  @override
  Future<List<Listing>> load() => onLoad?.call() ?? Future.value(List.of(rows));

  @override
  Future<void> publish(ListingDraft draft) async {
    rows.add(Listing('new', userId, draft.have, draft.want, 1, 'active'));
  }

  @override
  Future<void> edit(Listing row, ListingDraft draft) async {}

  @override
  Future<void> withdraw(Listing row) async {}

  @override
  Future<String> uploadPhoto(Uint8List bytes) async => 'photo';
}

void main() {
  Future<void> open(
    WidgetTester tester,
    FakeListings store, {
    bool matches = false,
  }) =>
      tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: MarketScreen(
              store: store,
              repository: FakeProposalRepository(),
              showMatches: matches,
              pick: pickOne,
            ),
          ),
        ),
      ));

  testWidgets('shows loading, then the empty state', (tester) async {
    final load = Completer<List<Listing>>();
    await open(tester, FakeListings()..onLoad = () => load.future);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    load.complete([]);
    await tester.pumpAndSettle();
    expect(find.text('No listings yet'), findsOneWidget);
  });

  testWidgets('shows a load error and recovers on retry', (tester) async {
    final store = FakeListings()
      ..onLoad = () => Future.error(Exception('offline'));
    await open(tester, store);
    await tester.pumpAndSettle();
    expect(find.text('Could not load listings'), findsOneWidget);

    store.onLoad = null;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('No listings yet'), findsOneWidget);
  });

  test('a session refresh keeps the loaded listings', () async {
    // Never connects: only equality is checked.
    final client = SupabaseClient('http://localhost', 'key');
    addTearDown(client.dispose);
    expect(listingsProvider(ListingStore(client, 'ahmed')),
        listingsProvider(ListingStore(client, 'ahmed')));
    expect(listingsProvider(ListingStore(client, 'ahmed')),
        isNot(listingsProvider(ListingStore(client, 'sara'))));
    expect(proposalsProvider(SupabaseProposalRepository(client)),
        proposalsProvider(SupabaseProposalRepository(client)));
  });

  testWidgets('switching tabs shows the shared rows, then new ones',
      (tester) async {
    final store = FakeListings()
      ..rows = [const Listing('1', 'ahmed', 'PlayStation', 'Camera', 1, 'active')];
    Widget tab(bool matches) => ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: MarketScreen(
                key: ValueKey(matches),
                store: store,
                repository: FakeProposalRepository(),
                showMatches: matches,
              ),
            ),
          ),
        );
    await tester.pumpWidget(tab(false));
    await tester.pumpAndSettle();
    store.rows
        .add(const Listing('2', 'sara', 'Camera', 'PlayStation', 1, 'active'));
    await tester.pumpWidget(tab(true));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('Direct exchange'), findsOneWidget);
  });

  testWidgets('a successful save appears in the list', (tester) async {
    await open(tester, FakeListings());
    await tester.pumpAndSettle();
    await tester.tap(find.text('New listing'));
    await tester.pumpAndSettle();
    await fillListing(tester,
        have: 'Laptop',
        category: 'Computers',
        wantCategory: 'Cameras',
        wantItem: 'Camera');
    await tester.tap(find.text('Publish'));
    await tester.pumpAndSettle();
    expect(find.text('Listing published'), findsOneWidget);
    expect(find.text('Laptop for Camera'), findsOneWidget);
  });

  testWidgets('a withdrawn match disappears after refresh', (tester) async {
    final store = FakeListings()
      ..rows = [
        const Listing('1', 'ahmed', 'PlayStation', 'Camera', 1, 'active'),
        const Listing('2', 'sara', 'Camera', 'PlayStation', 1, 'active'),
      ];
    await open(tester, store, matches: true);
    await tester.pumpAndSettle();
    expect(find.text('Direct exchange'), findsOneWidget);

    store.rows.removeLast();
    await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Direct exchange'), findsNothing);
    expect(find.text('No matches yet'), findsOneWidget);
  });
}
