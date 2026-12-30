import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trade/drafts.dart';
import 'package:trade/item_details.dart';
import 'package:trade/listing.dart';
import 'package:trade/market_screen.dart';

import 'listing_form_helper.dart';
import 'my_listings_test.dart' show FakeListings;
import 'proposals/fake_proposal_repository.dart';

Listing draft(String id, String have) => Listing(id, '', have, '', 1, 'draft',
    details: const ItemDetails(
        category: 'Phones',
        condition: ItemCondition.good,
        photos: ['photo'],
        specs: {'Storage': '256GB'}),
    minCondition: ItemCondition.likeNew);

class PublishingListings extends FakeListings {
  bool fail = false;
  final published = <ListingDraft>[];

  @override
  Future<void> publish(ListingDraft draft) async {
    if (fail) throw StateError('offline');
    published.add(draft);
  }

  @override
  Future<String> uploadPhoto(Uint8List bytes) async => 'photo';
}

void main() {
  /// A new container reads storage again, like restarting the app.
  Future<List<Listing>> stored(String user) {
    final container = ProviderContainer.test();
    return container.read(draftsProvider(user).future);
  }

  test('drafts are created, read, updated and deleted', () async {
    final container = ProviderContainer.test();
    final drafts = container.read(draftsProvider('ahmed').notifier);
    await Future.wait(
        [drafts.save(draft('1', 'iPhone')), drafts.save(draft('2', ''))]);
    final rows = await stored('ahmed');
    expect(rows.map((row) => row.have), ['iPhone', '']);
    expect(rows.first.toJson(), draft('1', 'iPhone').toJson());

    await drafts.save(draft('1', 'Pixel'));
    expect((await stored('ahmed')).map((row) => row.have), ['Pixel', '']);

    await drafts.delete('1');
    expect((await stored('ahmed')).single.id, '2');
    expect(await stored('sara'), isEmpty);
  });

  test('unreadable drafts are not overwritten', () async {
    SharedPreferences.setMockInitialValues({'listing_drafts_ahmed': '{'});
    final container = ProviderContainer.test(retry: (_, __) => null);
    final drafts = container.read(draftsProvider('ahmed').notifier);
    await expectLater(drafts.save(draft('1', 'iPhone')), throwsFormatException);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('listing_drafts_ahmed'), '{');
  });

  /// Read directly, because a provider needs real timers to load.
  Future<List<dynamic>> savedRows() async {
    final prefs = await SharedPreferences.getInstance();
    return jsonDecode(prefs.getString('listing_drafts_ahmed') ?? '[]') as List;
  }

  Future<PublishingListings> open(WidgetTester tester) async {
    final store = PublishingListings();
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: MarketScreen(
            store: store,
            repository: FakeProposalRepository(),
            showMatches: false,
            pick: pickOne,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return store;
  }

  testWidgets('a draft is saved, continued and deleted', (tester) async {
    await open(tester);
    await tester.tap(find.text('New listing'));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('From gallery'));
    await tapVisible(tester, find.text('Next'));
    await tester.enterText(field('Brand and model'), 'Pixel 8');
    await tester.tap(find.text('Save draft'));
    await tester.pumpAndSettle();
    expect(find.text('Draft saved on this phone'), findsOneWidget);

    await tester.tap(find.text('Pixel 8'));
    await tester.pumpAndSettle();
    await openStep(tester, 'Item');
    await tester.enterText(field('Brand and model'), 'Pixel 9');
    await tester.tap(find.text('Save draft'));
    await tester.pumpAndSettle();
    expect(find.text('Pixel 9'), findsOneWidget);
    expect(find.text('Pixel 8'), findsNothing);

    await tester.tap(find.byTooltip('Delete draft'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(find.text('Pixel 9'), findsOneWidget);
    await tester.tap(find.byTooltip('Delete draft'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Pixel 9'), findsNothing);
    expect(await savedRows(), isEmpty);
  });

  testWidgets('publishing removes the draft, a failure keeps it',
      (tester) async {
    const saved = Listing('1', '', 'Pixel 9', '', 1, 'draft',
        details: ItemDetails(
            category: 'Phones',
            condition: ItemCondition.good,
            description: 'One year old',
            photos: ['photo'],
            area: 'Maadi',
            faults: '',
            specs: {'Storage': '256GB'}),
        wantCategory: 'Cameras');
    SharedPreferences.setMockInitialValues({
      'listing_drafts_ahmed': jsonEncode([saved])
    });
    final store = await open(tester);
    store.fail = true;
    await tester.tap(find.text('Mine'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pixel 9'));
    await tester.pumpAndSettle();
    await openStep(tester, 'Review');
    await tester.tap(find.text('Publish'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not confirm the save'), findsOneWidget);
    expect(await savedRows(), hasLength(1));

    store.fail = false;
    await tester.tap(find.text('Publish'));
    await tester.pumpAndSettle();
    expect(store.published.single.have, 'Pixel 9');
    expect(find.text('Listing published'), findsOneWidget);
    expect(await savedRows(), isEmpty);
  });

  testWidgets('an undescribed fault is not saved as no faults',
      (tester) async {
    await open(tester);
    await tester.tap(find.text('New listing'));
    await tester.pumpAndSettle();
    // The step is built but not shown, so call its button directly.
    tester
        .widget<InkWell>(find.ancestor(
            of: find.text('Has faults', skipOffstage: false),
            matching: find.byType(InkWell, skipOffstage: false)))
        .onTap!();
    await tester.tap(find.text('Save draft'));
    await tester.pumpAndSettle();
    expect((await savedRows()).single['faults'], isNull);
  });
}
