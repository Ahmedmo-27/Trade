import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trade/item_details.dart';
import 'package:trade/listing.dart';
import 'package:trade/listing_detail_screen.dart';
import 'package:trade/listing_form_screen.dart';

import 'listing_form_helper.dart';

void main() {
  Future<void> openForm(
    WidgetTester tester,
    Future<void> Function(ListingDraft) onSave, {
    Listing? listing,
    int picked = 1,
    Future<String> Function(Uint8List)? onUpload,
    PickPhotos? pick,
    List<String> areas = const [],
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<bool>(
            builder: (_) => ListingFormScreen(
              listing: listing,
              areas: areas,
              onSave: onSave,
              onUpload: onUpload ?? (bytes) async => 'photo-${bytes.single}',
              pick: pick ??
                  ({required camera}) async => [
                        for (var i = 0; i < picked; i++) Uint8List.fromList([i])
                      ],
            ),
          )),
          child: const Text('Open'),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Future<void> fill(WidgetTester tester, {String wantItem = ''}) => fillListing(
        tester,
        have: ' Canon EOS R50 ',
        category: 'Cameras',
        wantCategory: 'Phones',
        wantItem: wantItem,
      );

  testWidgets('each step is checked before the next', (tester) async {
    await openForm(tester, (_) async {});
    // Jumping ahead stops at the first step with something missing.
    await openStep(tester, 'Review');
    expect(find.text('Add at least one photo'), findsOneWidget);
    await tapVisible(tester, find.text('From gallery'));
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a category'), findsOneWidget);
    expect(find.text('Enter your item'), findsOneWidget);
    expect(find.textContaining('Step 2 of 6'), findsOneWidget);
    expect(find.text('Publish'), findsNothing);
  });

  testWidgets('a phone on its side leaves room for the form', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(640, 360);
    addTearDown(tester.view.reset);
    await openForm(tester, (_) async {});
    expect(tester.getSize(find.byType(IndexedStack)).height, greaterThan(200));
    await tapVisible(tester, find.text('From gallery'));
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Step 2 of 6'), findsOneWidget);
  });

  testWidgets('Back returns to the last step with its text', (tester) async {
    await openForm(tester, (_) async {});
    await fill(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.textContaining('Step 5 of 6'), findsOneWidget);
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Two years old, works well'), findsOneWidget);
    expect(find.byType(ListingFormScreen), findsOneWidget);
  });

  testWidgets('saves every detail and reads as any item in the category',
      (tester) async {
    ListingDraft? saved;
    await openForm(tester, (draft) async => saved = draft, picked: 2);
    await fill(tester);
    await openStep(tester, 'Details');
    await tapVisible(tester, find.text('Charger'));
    await openStep(tester, 'Wanted');
    await tapVisible(tester, find.text('Like new or better'));
    await openStep(tester, 'Review');
    await tester.tap(find.text('Publish'));
    await tester.pumpAndSettle();
    expect(saved!.toJson(), {
      'have': 'Canon EOS R50',
      'want': 'Any phone',
      'category': 'Cameras',
      'condition': 'like_new',
      'description': 'Two years old, works well',
      'photos': ['photo-0', 'photo-1'],
      'area': 'Maadi',
      'destination': null,
      'faults': '',
      'specs': {'Lens': 'My Lens'},
      'included': ['Charger'],
      'want_category': 'Phones',
      'want_item': null,
      'want_min_condition': 'like_new',
    });
    expect(find.byType(ListingFormScreen), findsNothing);
  });

  testWidgets('a listed place can be picked as the destination',
      (tester) async {
    ListingDraft? saved;
    await openForm(tester, (draft) async => saved = draft,
        areas: ['Dokki', 'Maadi']);
    await fill(tester);
    await openStep(tester, 'Details');
    final going = field('Where you are going (optional)');
    await tester.enterText(going, 'x');
    await openStep(tester, 'Review');
    expect(find.text('Enter at least 2 characters'), findsOneWidget);
    await tester.enterText(going, 'dok');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dokki'));
    await openStep(tester, 'Review');
    expect(find.text('Cameras · Like new · Maadi, going to Dokki'),
        findsOneWidget);
    await tester.tap(find.text('Publish'));
    await tester.pumpAndSettle();
    expect(saved!.details.area, 'Maadi');
    expect(saved!.details.destination, 'Dokki');
  });

  testWidgets('"Other" needs a wanted item, and it must differ',
      (tester) async {
    await openForm(tester, (_) async {});
    await fill(tester);
    await openStep(tester, 'Wanted');
    await tapVisible(tester, find.text('Change'));
    await chooseCategory(tester, 'Wanted category', 'Other');
    await openStep(tester, 'Review');
    expect(find.text('Enter the item you want'), findsOneWidget);
    await tester.enterText(field('Wanted brand or model'), 'canon  eos r50');
    await openStep(tester, 'Review');
    expect(find.text('Choose a different item'), findsOneWidget);
    expect(find.text('Publish'), findsNothing);
  });

  testWidgets('keeps five photos and removes one', (tester) async {
    await openForm(tester, (_) async {}, picked: 7);
    await tester.tap(find.text('From gallery'));
    await tester.pumpAndSettle();
    expect(find.text('5 of 5 photos'), findsOneWidget);
    expect(find.textContaining('The rest were left out'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove photo 1'));
    await tester.pumpAndSettle();
    expect(find.text('4 of 5 photos'), findsOneWidget);
  });

  testWidgets('another photo can become the cover', (tester) async {
    ListingDraft? saved;
    await openForm(tester, (draft) async => saved = draft, picked: 2);
    await fill(tester);
    await openStep(tester, 'Photos');
    await tapVisible(tester, find.byTooltip('Make photo 2 the cover'));
    await openStep(tester, 'Review');
    await tester.tap(find.text('Publish'));
    await tester.pumpAndSettle();
    expect(saved!.details.photos, ['photo-1', 'photo-0']);
  });

  testWidgets('a new category drops the old answers', (tester) async {
    ListingDraft? saved;
    await openForm(tester, (draft) async => saved = draft);
    await fill(tester);
    await openStep(tester, 'Details');
    await tapVisible(tester, find.text('Charger'));
    await openStep(tester, 'Item');
    await tapVisible(tester, find.text('Change'));
    await chooseCategory(tester, 'Category', 'Clothing');
    expect(find.text('My Lens'), findsNothing);
    await tester.enterText(field('Size'), 'M');
    await openStep(tester, 'Details');
    expect(find.text('Charger'), findsNothing);
    await openStep(tester, 'Review');
    await tester.tap(find.text('Publish'));
    await tester.pumpAndSettle();
    expect(saved!.details.specs, {'Size': 'M'});
    expect(saved!.details.included, isEmpty);
  });

  testWidgets('faults must be described', (tester) async {
    ListingDraft? saved;
    await openForm(tester, (draft) async => saved = draft);
    await fill(tester);
    await openStep(tester, 'Condition');
    await tapVisible(tester, find.text('Has faults'));
    await openStep(tester, 'Review');
    expect(find.text('Describe the faults'), findsOneWidget);
    await tester.enterText(field('What is wrong with it?'), 'Cracked screen');
    await openStep(tester, 'Review');
    await tester.tap(find.text('Publish'));
    await tester.pumpAndSettle();
    expect(saved!.details.faults, 'Cracked screen');
  });

  testWidgets('the review shows the listing before saving', (tester) async {
    var calls = 0;
    await openForm(tester, (_) async => calls++);
    await fill(tester);
    expect(find.text('Cameras · Like new · Maadi'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('Any phone'), findsOneWidget);
    expect(calls, 0);
  });

  testWidgets('an older listing does not claim to have no faults',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: ListingDetailScreen(item: 'Bike', details: ItemDetails())));
    expect(find.text('No known faults'), findsNothing);
  });

  testWidgets('photos from the camera and gallery join the same listing',
      (tester) async {
    final sources = <bool>[];
    await openForm(tester, (_) async {}, pick: ({required camera}) async {
      sources.add(camera);
      return [
        Uint8List.fromList([sources.length])
      ];
    });
    await tapVisible(tester, find.text('Take photo'));
    await tapVisible(tester, find.text('From gallery'));
    expect(sources, [true, false]);
    expect(find.text('2 of 5 photos'), findsOneWidget);
  });

  testWidgets('a camera that will not open says so', (tester) async {
    await openForm(tester, (_) async {},
        pick: ({required camera}) =>
            throw PlatformException(code: 'no_available_camera'));
    await tapVisible(tester, find.text('Take photo'));
    expect(find.textContaining('Could not open the camera'), findsOneWidget);
    expect(find.text('0 of 5 photos'), findsOneWidget);
  });

  testWidgets('a failed upload keeps earlier photos', (tester) async {
    await openForm(tester, (_) async {}, picked: 2, onUpload: (bytes) async {
      if (bytes.single == 1) throw Exception('offline');
      return 'photo-0';
    });
    await tester.tap(find.text('Take photo'));
    await tester.pumpAndSettle();
    expect(find.text('1 of 5 photos'), findsOneWidget);
    expect(find.textContaining('Could not add the photo'), findsOneWidget);
  });

  testWidgets('a double tap saves once', (tester) async {
    var calls = 0;
    final save = Completer<void>();
    await openForm(tester, (_) {
      calls++;
      return save.future;
    });
    await fill(tester);
    await tester.tap(find.text('Publish'));
    await tester.tap(find.text('Publish'));
    await tester.pump();
    expect(calls, 1);
    expect(find.text('Saving...'), findsOneWidget);

    save.complete();
    await tester.pumpAndSettle();
    expect(find.byType(ListingFormScreen), findsNothing);
  });

  testWidgets('a failed save keeps the input', (tester) async {
    await openForm(tester, (_) async => throw Exception('offline'));
    await fill(tester, wantItem: 'Pixel 9');
    await tester.tap(find.text('Publish'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not confirm the save'), findsOneWidget);
    await openStep(tester, 'Wanted');
    expect(find.text('Pixel 9'), findsOneWidget);
  });

  testWidgets('an older listing keeps its text when edited', (tester) async {
    await openForm(tester, (_) async {},
        listing: const Listing('1', 'a', 'Bike', 'Drum', 1, 'active'));
    expect(find.text('Bike', skipOffstage: false), findsOneWidget);
    expect(find.text('Drum', skipOffstage: false), findsOneWidget);
  });

  test('every category fits the wanted text', () {
    for (final category in itemCategories.values) {
      expect(category.any.length, lessThanOrEqualTo(80));
      expect(itemGroups, contains(category.group));
    }
  });

  test('the database accepts exactly these categories', () {
    final sql = File('supabase/migrations/20261230000000_open_offers.sql')
        .readAsStringSync();
    for (final column in ['category', 'want_category']) {
      final list = RegExp('check \\($column in \\(([^)]*)\\)')
          .firstMatch(sql)!
          .group(1)!;
      expect(RegExp("'([^']*)'").allMatches(list).map((m) => m.group(1)),
          unorderedEquals(itemCategories.keys));
    }
  });
}
