import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trade/main.dart' as app;
import 'package:trade/main.dart';
import 'package:trade/proposals/proposals_screen.dart';

import 'proposals/fake_proposal_repository.dart';

void main() {
  testWidgets('opens the matching tab and the proposals screen', (tester) async {
    await tester.pumpWidget(TradeApp(
      pages: [
      const Text('Marketplace'),
      const Text('Exchange results'),
      ProposalsScreen(
        currentUserId: 'ahmed',
        repository: FakeProposalRepository(),
      ),
    ]));
    expect(find.text('Marketplace'), findsOneWidget);

    await tester.tap(find.text('Matches'));
    await tester.pumpAndSettle();
    expect(find.text('Exchange results'), findsOneWidget);

    await tester.tap(find.text('Proposals'));
    await tester.pumpAndSettle();
    expect(find.text('No proposals received yet.'), findsOneWidget);
  });

  testWidgets('the theme button switches to dark mode and back', (tester) async {
    await tester.pumpWidget(const TradeApp(pages: [SizedBox(), SizedBox(), SizedBox()]));
    Brightness brightness() =>
        Theme.of(tester.element(find.byType(Scaffold))).brightness;
    expect(brightness(), Brightness.light);

    await tester.tap(find.byTooltip('Switch to dark mode'));
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.dark);

    await tester.tap(find.byTooltip('Switch to light mode'));
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.light);
  });

  // Tests run without --dart-define, so the settings are missing here.
  testWidgets('explains missing Supabase settings instead of hanging', (tester) async {
    // runApp's warm-up frame breaks the icon animation under the fake clock.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await app.main();
    await tester.pumpAndSettle();
    expect(find.text('Supabase settings are missing'), findsOneWidget);
    expect(find.textContaining('--dart-define-from-file=client.json'), findsOneWidget);
  });
}
