import 'package:flutter_test/flutter_test.dart';
import 'package:trade/main.dart';
import 'package:trade/proposals/proposals_screen.dart';

import 'proposals/fake_proposal_repository.dart';

void main() {
  testWidgets('opens the matching placeholder and the proposals screen', (tester) async {
    await tester.pumpWidget(TradeApp(
      proposals: ProposalsScreen(
        currentUserId: 'ahmed',
        repository: FakeProposalRepository(),
      ),
    ));
    expect(find.text('Listing and wish list features are pending.'), findsOneWidget);

    await tester.tap(find.text('Matches'));
    await tester.pumpAndSettle();
    expect(find.text('Trade matching is pending.'), findsOneWidget);

    await tester.tap(find.text('Proposals'));
    await tester.pumpAndSettle();
    expect(find.text('No proposals received yet.'), findsOneWidget);
  });
}
