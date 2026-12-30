import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trade/item_details.dart';

Finder field(String label) => find.widgetWithText(TextFormField, label);

/// Stands in for the photo picker with one photo.
Future<List<Uint8List>> pickOne({required bool camera}) async => [Uint8List(1)];

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  // A focused field scrolls itself back into view.
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Opens a step, such as "Item", by its icon.
Future<void> openStep(WidgetTester tester, String name) =>
    tapVisible(tester, find.byTooltip(name));

/// [label] is "Category" or "Wanted category".
Future<void> chooseCategory(
    WidgetTester tester, String label, String name) async {
  for (final text in [itemCategories[name]!.group, name]) {
    await tapVisible(
        tester,
        find.descendant(
            of: find.byKey(ValueKey(label)), matching: find.text(text)));
  }
}

/// Fills every required field and stops at the review. [wantItem] may be left out to accept anything.
/// The screen's picker must return a photo.
Future<void> fillListing(
  WidgetTester tester, {
  required String have,
  required String category,
  required String wantCategory,
  String wantItem = '',
}) async {
  await tapVisible(tester, find.text('From gallery'));
  await tapVisible(tester, find.text('Next'));
  await chooseCategory(tester, 'Category', category);
  await tester.enterText(field('Brand and model'), have);
  for (final spec in itemCategories[category]!.specs) {
    if (spec.required) {
      await tester.enterText(field(spec.label), 'My ${spec.label}');
    }
  }
  await tapVisible(tester, find.text('Next'));
  await tapVisible(tester, find.text('Like new'));
  await tapVisible(tester, find.text('No known faults'));
  await tapVisible(tester, find.text('Next'));
  await tester.enterText(field('Description'), 'Two years old, works well');
  await tester.enterText(field('Where you are'), 'Maadi');
  await tapVisible(tester, find.text('Next'));
  await chooseCategory(tester, 'Wanted category', wantCategory);
  await tester.enterText(field('Wanted brand or model (optional)'), wantItem);
  await tapVisible(tester, find.text('Next'));
}
