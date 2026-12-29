import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trade/listing.dart';
import 'package:trade/listing_store.dart';
import 'package:trade/market_screen.dart';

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
  Future<void> publish(String have, String want) async {
    rows.add(Listing('new', userId, have, want, 1, 'active'));
  }

  @override
  Future<void> edit(Listing row, String have, String want) async {}

  @override
  Future<void> withdraw(Listing row) async {}
}

void main() {
  Future<void> open(
    WidgetTester tester,
    FakeListings store, {
    bool matches = false,
  }) =>
      tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: MarketScreen(
            store: store,
            repository: FakeProposalRepository(),
            showMatches: matches,
          ),
        ),
      ));

  testWidgets('shows loading, then the empty state', (tester) async {
    final load = Completer<List<Listing>>();
    await open(tester, FakeListings()..onLoad = () => load.future);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    load.complete([]);
    await tester.pumpAndSettle();
    expect(find.text('No listings yet.'), findsOneWidget);
  });

  testWidgets('shows a load error and recovers on retry', (tester) async {
    final store = FakeListings()
      ..onLoad = () => Future.error(Exception('offline'));
    await open(tester, store);
    await tester.pumpAndSettle();
    expect(find.text('Could not load listings. Retry'), findsOneWidget);

    store.onLoad = null;
    await tester.tap(find.text('Could not load listings. Retry'));
    await tester.pumpAndSettle();
    expect(find.text('No listings yet.'), findsOneWidget);
  });

  testWidgets('a successful save appears in the list', (tester) async {
    await open(tester, FakeListings());
    await tester.pumpAndSettle();
    await tester.tap(find.text('New listing'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Laptop');
    await tester.enterText(find.byType(TextFormField).last, 'Camera');
    await tester.tap(find.text('Publish'));
    await tester.pumpAndSettle();
    expect(find.text('Listing published'), findsOneWidget);
    expect(find.text('Laptop for Camera'), findsOneWidget);
  });

  testWidgets('rejects blank and identical items', (tester) async {
    final store = FakeListings();
    await open(tester, store);
    await tester.pumpAndSettle();
    await tester.tap(find.text('New listing'));
    await tester.pumpAndSettle();
    final have = find.byType(TextFormField).first;
    final want = find.byType(TextFormField).last;

    await tester.enterText(have, '   ');
    await tester.enterText(want, '   ');
    await tester.tap(find.text('Publish'));
    await tester.pump();
    expect(find.text('Enter your item'), findsOneWidget);
    expect(find.text('Enter the item you want'), findsOneWidget);

    await tester.enterText(have, 'Road  Bike');
    await tester.enterText(want, ' road bike ');
    await tester.tap(find.text('Publish'));
    await tester.pump();
    expect(find.text('Choose a different item'), findsOneWidget);
    expect(store.rows, isEmpty);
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
