import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trade/browse.dart';
import 'package:trade/item_details.dart';
import 'package:trade/listing.dart';
import 'package:trade/listing_store.dart';
import 'package:trade/market_screen.dart';
import 'package:trade/proposals/proposal_preview_screen.dart';
import 'package:trade/theme.dart';

import 'listing_form_helper.dart';
import 'proposals/fake_proposal_repository.dart';

const phone = Listing('1', 'sara', 'iPhone 15 Pro', 'Any camera', 1, 'active',
    details: ItemDetails(
        category: 'Phones',
        condition: ItemCondition.good,
        area: 'Maadi',
        destination: 'Dokki',
        specs: {'Storage': '256GB'}),
    wantCategory: 'Cameras');
const tablet = Listing('2', 'aly', 'iPad Air', 'iPhone', 2, 'active',
    details: ItemDetails(
        category: 'Tablets', condition: ItemCondition.likeNew, area: 'maadi '),
    wantCategory: 'Phones',
    wantItem: 'iPhone');
const bike = Listing('3', 'aly', 'Trek Marlin', 'Any book', 1, 'active',
    details: ItemDetails(
        category: 'Bicycles', condition: ItemCondition.good, area: 'Dokki'),
    wantCategory: 'Books');
const old = Listing('4', 'sara', 'Kite', 'Rope', 1, 'active');
const gone = Listing('5', 'sara', 'iPhone 8', 'Rope', 1, 'withdrawn');
const mine = Listing('6', 'ahmed', 'Canon R50', 'Any laptop', 3, 'active',
    details: ItemDetails(category: 'Cameras', condition: ItemCondition.good),
    wantCategory: 'Computers');
const all = [phone, tablet, bike, old, gone, mine];

class _Store implements Listings {
  _Store(this.rows);

  final List<Listing> rows;

  @override
  String get userId => 'ahmed';
  @override
  Future<List<Listing>> load() async => rows;
  @override
  Future<void> publish(ListingDraft draft) async => rows.insert(
      0,
      Listing('new', userId, draft.have, draft.want, 1, 'active',
          details: draft.details, wantCategory: draft.wantCategory));
  @override
  Future<void> edit(Listing row, ListingDraft draft) =>
      throw StateError('edit');
  @override
  Future<void> withdraw(Listing row) => throw StateError('withdraw');
  @override
  Future<String> uploadPhoto(Uint8List bytes) async => 'photo';
}

void main() {
  List<String> ids(List<Listing> rows) => [for (final row in rows) row.id];

  test('search finds what is offered, by any detail', () {
    expect(ids(searchListings(all)), ['1', '2', '3', '4', '6']);
    // Not the tablet, whose owner wants an iPhone, nor the withdrawn one.
    expect(ids(searchListings(all, query: ' IPHONE  15 ')), ['1']);
    expect(ids(searchListings(all, query: 'iphone')), ['1']);
    expect(ids(searchListings(all, query: '256gb maadi')), ['1']);
    expect(ids(searchListings(all, query: 'vehicles')), ['3']);
    expect(ids(searchListings(all, query: 'kite')), ['4']);
  });

  test('filters combine', () {
    expect(ids(searchListings(all, group: 'Mobiles & Tablets')), ['1', '2']);
    expect(ids(searchListings(all, category: 'Tablets')), ['2']);
    expect(ids(searchListings(all, area: 'Maadi')), ['1', '2']);
    expect(
        ids(searchListings(all, area: 'Maadi', condition: ItemCondition.good)),
        ['1']);
    expect(ids(searchListings(all, wantedFrom: [mine])), ['1']);
    expect(searchListings(all, wantedFrom: []), isEmpty);
  });

  test('says how long ago an item was listed', () {
    final now = DateTime.utc(2026, 12, 30, 12);
    String ago(Duration age) => listedAgo(now.subtract(age), now);
    // A phone's clock can be behind the server's.
    expect(ago(const Duration(minutes: -5)), 'Just now');
    expect(ago(const Duration(hours: 1)), '1 hour ago');
    expect(ago(const Duration(days: 2)), '2 days ago');
    expect(ago(const Duration(days: 45)), '1 month ago');
    expect(ago(const Duration(days: 800)), '2 years ago');
  });

  late FakeProposalRepository repository;

  Future<void> open(WidgetTester tester,
      {List<Listing> rows = all, Size size = const Size(400, 1600)}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    repository = FakeProposalRepository();
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        theme: tradeTheme(Brightness.light),
        home: Scaffold(
          appBar: AppBar(),
          body: MarketScreen(
              store: _Store(rows),
              repository: repository,
              showMatches: false,
              pick: pickOne),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('a category opens its subcategories, and back goes home',
      (tester) async {
    await open(tester);
    expect(find.text('Newly listed'), findsOneWidget);
    // The tile is first, above the row of the same name.
    await tap(tester, find.text('Mobiles & Tablets').first);
    expect(find.text('2 listings'), findsOneWidget);
    await tap(tester, find.text('Tablets'));
    expect(find.text('1 listing'), findsOneWidget);
    expect(find.text('iPad Air'), findsOneWidget);
    expect(find.text('iPhone 15 Pro'), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Newly listed'), findsOneWidget);
  });

  testWidgets('category rows appear once the first row is full',
      (tester) async {
    await open(tester, rows: [phone]);
    expect(find.text('iPhone 15 Pro'), findsOneWidget);
    expect(find.text('Maadi, going to Dokki'), findsOneWidget);
    expect(find.text('See all'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await open(tester, rows: List.filled(11, phone));
    expect(find.text('See all'), findsNWidgets(2));
  });

  testWidgets('scrolling does not tint the app bar', (tester) async {
    await open(tester, size: const Size(400, 500));
    // Elevation is what tints it.
    double bar() => tester
        .widget<Material>(find
            .descendant(
                of: find.byType(AppBar), matching: find.byType(Material))
            .first)
        .elevation;
    final before = bar();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(find.text('Fashion').hitTestable(), findsNothing);
    expect(bar(), before);
  });

  testWidgets('no results can be cleared', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'piano');
    await tester.pumpAndSettle();
    expect(find.text('No results'), findsOneWidget);
    await tap(tester, find.text('Clear filters'));
    expect(find.text('5 listings'), findsOneWidget);
  });

  testWidgets('filters narrow the results and show how many are on',
      (tester) async {
    await open(tester);
    await tap(tester, find.byTooltip('Filters'));
    await tap(tester, find.widgetWithText(ChoiceChip, 'Maadi'));
    await tap(tester, find.text('Wants something I have'));
    await tap(tester, find.text('Show results'));
    expect(find.text('1 listing'), findsOneWidget);
    expect(find.text('iPhone 15 Pro'), findsOneWidget);
    expect(find.widgetWithText(Badge, '2'), findsOneWidget);
  });

  testWidgets('any listing can be offered one of my items', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'trek');
    await tester.pumpAndSettle();
    await tap(tester, find.text('Trek Marlin'));
    await tap(tester, find.text('Offer a trade'));
    expect(find.text('The owner wants: Any book'), findsOneWidget);
    await tap(tester, find.text('Canon R50'));
    final screen = tester
        .widget<ProposalPreviewScreen>(find.byType(ProposalPreviewScreen));
    expect(screen.participants.map((p) => p.listingId), ['6', '3']);
    repository.onCreate =
        () async => proposalOf(screen.participants, accepted: {'ahmed'});
    await tap(tester, find.text('Confirm'));
    expect(repository.createCalls.single.$1, ['6', '3']);
    expect(repository.createCalls.single.$2, [3, 1]);
  });

  testWidgets('my own listing has no offer button', (tester) async {
    await open(tester, rows: [mine]);
    await tap(tester, find.text('Canon R50').first);
    expect(find.text('Item details'), findsOneWidget);
    expect(find.text('Offer a trade'), findsNothing);
  });

  testWidgets('without a listing, an offer starts with a new one',
      (tester) async {
    await open(tester, rows: [bike].toList());
    await tap(tester, find.text('Trek Marlin').first);
    await tap(tester, find.text('Offer a trade'));
    await tap(tester, find.text('List an item to offer it'));
    expect(find.text('Show your item'), findsOneWidget);
    await fillListing(tester,
        have: 'Clean Code', category: 'Books', wantCategory: 'Bicycles');
    await tap(tester, find.text('Publish'));
    // Back on the same item, which can now be answered.
    await tap(tester, find.text('Offer a trade'));
    expect(find.text('What they want'), findsOneWidget);
    await tap(tester, find.text('Clean Code'));
    expect(find.byType(ProposalPreviewScreen), findsOneWidget);
  });

  testWidgets('fits a narrow phone with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    // An overflow fails the test.
    await open(tester, size: const Size(320, 640));
    await tester.enterText(find.byType(TextField), 'a');
    await tester.pumpAndSettle();
    expect(find.byTooltip('Back to all categories'), findsOneWidget);
    await tap(tester, find.byTooltip('Filters'));
    expect(find.text('Condition'), findsOneWidget);
  });
}
