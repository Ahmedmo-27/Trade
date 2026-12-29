import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trade/account.dart';
import 'package:trade/main.dart';

void main() {
  testWidgets('Account shows contact details and handles validation and retry',
      (tester) async {
    var calls = 0;
    String? saved;
    await tester.pumpWidget(TradeApp(
      pages: const [SizedBox(), SizedBox(), SizedBox()],
      account: AccountScreen(
          email: 'ali@example.com',
          onSave: (mobile, photo) async {
            calls++;
            if (calls == 1) throw Exception('Offline');
            saved = mobile;
          }),
    ));
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(find.text('ali@example.com'), findsOneWidget);
    expect(find.text('Not provided'), findsOneWidget);
    await tester.tap(find.text('Edit profile'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    Future<void> save() async {
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
    }

    await tester.enterText(fields.first, 'abc');
    await tester.enterText(fields.last, 'bad');
    await save();
    expect(calls, 0);
    expect(find.text('Enter 7 to 15 digits'), findsOneWidget);
    expect(find.text('Use an HTTPS photo link'), findsOneWidget);
    await tester.enterText(fields.first, '01012345678');
    await tester.enterText(fields.last, 'https://example.com/me.png');
    await save();
    expect(find.text('Could not save. Please try again.'), findsOneWidget);
    await save();
    expect(saved, '01012345678');
    expect(find.text('Profile saved'), findsOneWidget);
  });
}
