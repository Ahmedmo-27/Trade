import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trade/market_screen.dart';

void main() {
  Future<void> openForm(
    WidgetTester tester,
    Future<void> Function(String, String) onSave,
  ) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showDialog<bool>(
            context: context,
            builder: (_) => ListingDialog(onSave: onSave),
          ),
          child: const Text('Open'),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Future<void> fill(WidgetTester tester, String have, String want) async {
    await tester.enterText(find.byType(TextFormField).first, have);
    await tester.enterText(find.byType(TextFormField).last, want);
  }

  testWidgets('shows inline errors and does not save', (tester) async {
    var calls = 0;
    await openForm(tester, (_, __) async => calls++);
    await tester.tap(find.text('Publish'));
    await tester.pump();
    expect(find.text('Enter your item'), findsOneWidget);
    expect(find.text('Enter the item you want'), findsOneWidget);
    expect(calls, 0);
  });

  testWidgets('a double tap saves once', (tester) async {
    var calls = 0;
    final save = Completer<void>();
    await openForm(tester, (_, __) {
      calls++;
      return save.future;
    });
    await fill(tester, 'Laptop', 'Camera');
    await tester.tap(find.text('Publish'));
    await tester.tap(find.text('Publish'));
    await tester.pump();
    expect(calls, 1);
    expect(find.text('Saving...'), findsOneWidget);

    save.complete();
    await tester.pumpAndSettle();
    expect(find.byType(ListingDialog), findsNothing);
  });

  testWidgets('a failed save keeps the input', (tester) async {
    await openForm(tester, (_, __) async => throw Exception('offline'));
    await fill(tester, 'Laptop', 'Camera');
    await tester.tap(find.text('Publish'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not confirm the save'), findsOneWidget);
    expect(find.text('Laptop'), findsOneWidget);
    expect(find.text('Camera'), findsOneWidget);
  });
}
