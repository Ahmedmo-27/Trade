import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;
import 'package:trade/login.dart';
import 'package:trade/proposals/proposal_widgets.dart';

void main() {
  testWidgets('rejects empty sign in before network access', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Login()));
    await tester.tap(find.text('Sign in'));
    await tester.pump();
    expect(find.text('Enter your email'), findsOneWidget);
    expect(find.text('Enter your password'), findsOneWidget);
  });


  testWidgets('registration validates locally and clears password on switch',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Login()));
    await tester.tap(find.text('Create a Trade account'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Email'), 'invalid@');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'), '123');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Confirm password'), '124');
    await tester.ensureVisible(find.text('Create account'));
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your first name'), findsOneWidget);
    expect(find.text('Enter your last name'), findsOneWidget);
    expect(find.textContaining('Enter a mobile number'), findsOneWidget);
    expect(find.text('Enter a valid email address'), findsOneWidget);
    expect(find.text('Use at least 6 characters'), findsOneWidget);
    expect(find.text('The passwords do not match'), findsOneWidget);
    await tester.ensureVisible(find.text('Back to sign in'));
    await tester.tap(find.text('Back to sign in'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField).last).controller!.text, isEmpty);
  });

  testWidgets('a rejected sign in shows an error, and the password can be shown',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Login(
        authenticate: (_, __, ___) async =>
            throw const AuthException('Invalid login credentials'),
      ),
    ));
    await tester.enterText(find.byType(TextFormField).first, 'aly@example.com');
    await tester.enterText(find.byType(TextFormField).last, 'wrong-password');
    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField).last).obscureText,
        isFalse);
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ErrorNotice, 'Invalid login credentials'),
        findsOneWidget);
  });
}
