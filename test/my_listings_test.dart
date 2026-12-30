import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trade/item_details.dart';
import 'package:trade/listing.dart';
import 'package:trade/listing_store.dart';
import 'package:trade/market_screen.dart';

import 'listing_form_helper.dart';
import 'proposals/fake_proposal_repository.dart';

class FakeListings implements Listings {
  @override
  final String userId = 'ahmed';

  final rows = [
    const Listing('1', 'ahmed', 'PlayStation', 'Camera', 1, 'active',
        details: ItemDetails(
            category: 'Gaming',
            condition: ItemCondition.good,
            description: 'One controller',
            photos: ['photo'],
            area: 'Maadi',
            faults: 'Loose stick',
            specs: {'Platform': 'PS5'},
            included: ['Charger']),
        wantCategory: 'Cameras',
        wantItem: 'Camera',
        minCondition: ItemCondition.likeNew),
    const Listing('2', 'sara', 'Camera', 'Laptop', 1, 'active'),
    const Listing('3', 'ahmed', 'Book', 'Pen', 2, 'committed'),
  ];

  @override
  Future<List<Listing>> load() async => List.of(rows);

  @override
  Future<void> publish(ListingDraft draft) async {}

  @override
  Future<void> edit(Listing row, ListingDraft draft) async {
    rows[rows.indexOf(row)] =
        Listing(row.id, row.owner, draft.have, draft.want, row.version + 1, row.status);
  }

  @override
  Future<void> withdraw(Listing row) async {
    rows[rows.indexOf(row)] = Listing(
        row.id, row.owner, row.have, row.want, row.version + 1, 'withdrawn');
  }

  @override
  Future<String> uploadPhoto(Uint8List bytes) => throw StateError('upload');
}

void main() {
  Future<FakeListings> open(WidgetTester tester) async {
    final store = FakeListings();
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: MarketScreen(
              store: store,
              repository: FakeProposalRepository(),
              showMatches: false,
            ),
          ),
        ),
    ));
    await tester.pumpAndSettle();
    return store;
  }

  testWidgets('only my active listing can be changed', (tester) async {
    await open(tester);
    expect(find.text('Wants: Laptop'), findsOneWidget);
    expect(find.text('Book'), findsNothing);
    expect(find.byTooltip('Edit'), findsNothing);

    await tester.tap(find.text('Mine'));
    await tester.pumpAndSettle();
    expect(find.text('Camera for Laptop'), findsNothing);
    expect(find.text('Book for Pen'), findsOneWidget);
    // The committed listing adds no buttons.
    expect(find.byTooltip('Edit'), findsOneWidget);
    expect(find.byTooltip('Withdraw'), findsOneWidget);
  });

  testWidgets('an edit is saved and shown after reload', (tester) async {
    final store = await open(tester);
    await tester.tap(find.text('Mine'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit'));
    await tester.pumpAndSettle();
    await openStep(tester, 'Item');
    await tester.enterText(field('Brand and model'), 'Xbox');
    await openStep(tester, 'Review');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.rows.first.version, 2);
    expect(find.text('Xbox for Camera'), findsOneWidget);
  });

  testWidgets('a card opens the full details', (tester) async {
    await open(tester);
    await tester.tap(find.text('Mine'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Gaming · Good · Maadi'), findsOneWidget);
    await tester.tap(find.text('PlayStation for Camera'));
    await tester.pumpAndSettle();
    expect(find.text('One controller'), findsOneWidget);
    expect(find.text('Faults: Loose stick'), findsOneWidget);
    expect(find.text('PS5'), findsOneWidget);
    expect(find.text('Charger'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('Camera, Like new or better'), findsOneWidget);
  });

  testWidgets('withdrawal asks first, then hides the listing', (tester) async {
    final store = await open(tester);
    await tester.tap(find.text('Mine'));
    await tester.pumpAndSettle();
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
    expect(find.text('Your listing · withdrawn'), findsOneWidget);
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(find.text('Wants: Laptop'), findsWidgets);
    expect(find.textContaining('Wants: Camera'), findsNothing);
  });
}
