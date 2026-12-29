import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trade/listing.dart';
import 'package:trade/listing_store.dart';
import 'package:trade/market_screen.dart';

import 'proposals/fake_proposal_repository.dart';

class FakeListings implements Listings {
  @override
  final String userId = 'ahmed';

  final rows = [
    const Listing('1', 'ahmed', 'PlayStation', 'Camera', 1, 'active'),
    const Listing('2', 'sara', 'Camera', 'Laptop', 1, 'active'),
    const Listing('3', 'ahmed', 'Book', 'Pen', 2, 'committed'),
  ];

  @override
  Future<List<Listing>> load() async => List.of(rows);

  @override
  Future<void> publish(String have, String want) async {}

  @override
  Future<void> edit(Listing row, String have, String want) async {
    rows[rows.indexOf(row)] =
        Listing(row.id, row.owner, have, want, row.version + 1, row.status);
  }

  @override
  Future<void> withdraw(Listing row) async {
    rows[rows.indexOf(row)] = Listing(
        row.id, row.owner, row.have, row.want, row.version + 1, 'withdrawn');
  }
}

void main() {
  Future<FakeListings> open(WidgetTester tester) async {
    final store = FakeListings();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MarketScreen(
          store: store,
          repository: FakeProposalRepository(),
          showMatches: false,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return store;
  }

  testWidgets('only my active listing can be changed', (tester) async {
    await open(tester);
    expect(find.text('Camera for Laptop'), findsOneWidget);
    expect(find.text('Book for Pen'), findsNothing);
    expect(find.byTooltip('Edit'), findsOneWidget);
    expect(find.byTooltip('Withdraw'), findsOneWidget);

    await tester.tap(find.text('Mine'));
    await tester.pumpAndSettle();
    expect(find.text('Camera for Laptop'), findsNothing);
    expect(find.text('Book for Pen'), findsOneWidget);
    // The committed listing adds no buttons.
    expect(find.byTooltip('Edit'), findsOneWidget);
  });

  testWidgets('an edit is saved and shown after reload', (tester) async {
    final store = await open(tester);
    await tester.tap(find.byTooltip('Edit'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Xbox');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.rows.first.version, 2);
    expect(find.text('Xbox for Camera'), findsOneWidget);
  });

  testWidgets('withdrawal asks first, then hides the listing', (tester) async {
    final store = await open(tester);
    await tester.tap(find.byTooltip('Withdraw'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(store.rows.first.status, 'active');

    await tester.tap(find.byTooltip('Withdraw'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Withdraw'));
    await tester.pumpAndSettle();
    expect(store.rows.first.status, 'withdrawn');
    expect(find.text('PlayStation for Camera'), findsNothing);
  });
}
