import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;
import 'package:trade/account.dart';
import 'package:trade/main.dart';
import 'package:trade/proposals/proposal.dart';

void main() {
  test('A trade contact fills the name fields without moving the split', () {
    Map<String, String> fields(String name, [Map<String, dynamic>? current]) =>
        TraderContact(name: name, phone: '01012345678').nameFields(current);
    const mary = {'first_name': 'Mary Ann', 'last_name': 'Smith'};
    expect(fields('Mary Ann Smith', mary), isEmpty);
    expect(fields('Ali Hassan Omar', mary),
        {'first_name': 'Ali', 'last_name': 'Hassan Omar'});
    expect(fields('Ali'), {'first_name': 'Ali', 'last_name': ''});
  });

  testWidgets('Account shows contact details and handles validation and retry',
      (tester) async {
    var calls = 0;
    var uploads = 0;
    Uint8List? picked;
    Profile? saved;
    await tester.pumpWidget(TradeApp(
      pages: const [SizedBox(), SizedBox(), SizedBox()],
      account: AccountScreen(
          email: 'ali@example.com',
          onSave: (profile) async {
            calls++;
            if (calls == 1) throw Exception('Offline');
            saved = profile;
          },
          pick: ({required camera}) async => picked,
          onUpload: (bytes) async {
            uploads++;
            if (uploads == 1) throw Exception('Offline');
            return 'https://example.com/me.png';
          }),
    ));
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(find.text('ali@example.com'), findsOneWidget);
    expect(find.text('Not provided'), findsNWidgets(3));
    expect(find.text('Add your name'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Edit profile'), 100);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit profile'));
    await tester.pumpAndSettle();
    Finder field(String label) => find.widgetWithText(TextFormField, label);
    final mobile = field('Mobile number (WhatsApp)');
    Future<void> tap(String label) async {
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    const uploadError =
        'Could not add the photo. Check your connection and try again.';
    await tap('Save');
    expect(calls, 0);
    expect(find.textContaining('Enter a mobile number'), findsOneWidget);
    expect(find.text('Enter your first name'), findsOneWidget);
    expect(find.text('Enter your last name'), findsOneWidget);
    await tester.enterText(field('First name'), ' Ali ');
    await tester.enterText(field('Last name'), ' Hassan ');
    await tester.enterText(mobile, '01012345678');

    // Closing the picker without a photo changes nothing.
    await tap('From gallery');
    expect(uploads, 0);
    expect(find.text(uploadError), findsNothing);
    expect(find.text('Remove photo'), findsNothing);

    picked = Uint8List(1);
    await tap('From gallery');
    expect(find.text(uploadError), findsOneWidget);
    await tap('Take photo');
    expect(find.text(uploadError), findsNothing);
    expect(find.text('Remove photo'), findsOneWidget);

    await tap('Save');
    expect(find.text('Could not save. Please try again.'), findsOneWidget);
    await tap('Save');
    expect(saved, (
      firstName: 'Ali',
      lastName: 'Hassan',
      mobile: '01012345678',
      photo: 'https://example.com/me.png',
    ));
    expect(find.text('Profile saved'), findsOneWidget);
  });

  testWidgets('Removing the photo saves an empty one', (tester) async {
    String? saved;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AccountScreen(
            firstName: 'Ali',
            lastName: 'Hassan',
            area: 'Maadi',
            mobile: '01012345678',
            photo: 'https://example.com/me.png',
            onSave: (profile) async => saved = profile.photo),
      ),
    ));
    expect(find.text('Ali Hassan'), findsOneWidget);
    expect(find.text('Maadi'), findsOneWidget);
    for (final label in ['Edit profile', 'Remove photo', 'Save']) {
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(saved, '');
  });

  testWidgets('Email and password changes ask for the current password',
      (tester) async {
    final changes = <(String, String?, String?)>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AccountScreen(
          email: 'ali@example.com',
          pendingEmail: 'next@example.com',
          onChangeLogin: (current, {email, password}) async {
            if (current == 'wrong') {
              throw const AuthException('Your current password is wrong');
            }
            changes.add((current, email, password));
            return email == null;
          },
        ),
      ),
    ));
    expect(find.textContaining('Waiting to confirm next@example.com'),
        findsOneWidget);
    Finder field(String label) => find.widgetWithText(TextFormField, label);
    Future<void> save() async {
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
    }

    await tester.tap(find.byTooltip('Change email'));
    await tester.pumpAndSettle();
    await tester.enterText(field('New email'), 'ali@');
    await save();
    expect(find.text('Enter your current password'), findsOneWidget);
    expect(find.text('Enter a valid email address'), findsOneWidget);
    await tester.enterText(field('Current password'), 'wrong');
    await tester.enterText(field('New email'), ' new@example.com ');
    await save();
    expect(find.text('Your current password is wrong'), findsOneWidget);
    expect(changes, isEmpty);
    await tester.enterText(field('Current password'), 'old-pass');
    await save();
    expect(changes.single, ('old-pass', 'new@example.com', null));
    expect(find.textContaining('Open the links'), findsOneWidget);

    await tester.tap(find.byTooltip('Change password'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Current password'), 'old-pass');
    await tester.enterText(field('New password'), 'old-pass');
    await tester.enterText(field('Confirm new password'), 'other');
    await save();
    expect(find.text('Choose a different password'), findsOneWidget);
    expect(find.text('The passwords do not match'), findsOneWidget);
    await tester.enterText(field('New password'), 'new-pass');
    await tester.enterText(field('Confirm new password'), 'new-pass');
    await save();
    expect(changes.last, ('old-pass', null, 'new-pass'));
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('Location and places can be edited without the other details',
      (tester) async {
    var calls = 0;
    (String, List<String>)? saved;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AccountScreen(
          area: 'Maadi',
          places: const ['Dokki', 'Zamalek'],
          onSavePlaces: (area, places) async {
            calls++;
            if (calls == 1) throw Exception('Offline');
            saved = (area, places);
          },
        ),
      ),
    ));
    expect(find.text('Dokki, Zamalek'), findsOneWidget);
    expect(find.byTooltip('Edit location'), findsOneWidget);
    await tester.tap(find.byTooltip('Edit places'));
    await tester.pumpAndSettle();
    final location = find.widgetWithText(TextFormField, 'My location');
    final place =
        find.widgetWithText(TextFormField, "Add a place I'm willing to go");
    await tester.enterText(location, ' Nasr City ');
    await tester.tap(find.byTooltip('Remove Zamalek'));
    await tester.enterText(place, 'x');
    await tester.tap(find.byTooltip('Add place'));
    await tester.pumpAndSettle();
    expect(find.text('Enter at least 2 characters'), findsOneWidget);
    await tester.enterText(place, ' dokki ');
    await tester.tap(find.byTooltip('Add place'));
    await tester.pumpAndSettle();
    expect(find.byType(InputChip), findsOneWidget);
    // A typed place is kept even without tapping Add.
    await tester.enterText(place, 'Heliopolis');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Could not save. Please try again.'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(saved!.$1, 'Nasr City');
    expect(saved!.$2, ['Dokki', 'Heliopolis']);
    expect(find.text('Places saved'), findsOneWidget);
  });
}
