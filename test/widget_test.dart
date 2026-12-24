import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
}
