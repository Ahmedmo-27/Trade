import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trade/proposals/proposal.dart';
import 'package:trade/proposals/proposal_detail_screen.dart';
import 'package:trade/proposals/proposal_repository.dart';

import 'fake_proposal_repository.dart';

void main() {
  late FakeProposalRepository repository;
  setUp(() => repository = FakeProposalRepository());

  final received = proposalOf(threeWayTrade, accepted: {'mohamed'});

  Future<void> openDetail(WidgetTester tester, Proposal proposal) =>
      tester.pumpWidget(MaterialApp(
        home: ProposalDetailScreen(
          proposal: proposal,
          currentUserId: 'ahmed',
          repository: repository,
        ),
      ));

  testWidgets('shows every decision', (tester) async {
    await openDetail(tester, received);
    expect(find.text('You: waiting for an answer'), findsOneWidget);
    expect(find.text('Mohamed: accepted'), findsOneWidget);
    expect(find.text('Sara: waiting for an answer'), findsOneWidget);
  });

  testWidgets('no actions after answering, while others decide',
      (tester) async {
    await openDetail(
        tester, proposalOf(threeWayTrade, accepted: {'mohamed', 'ahmed'}));
    expect(find.text('Accept'), findsNothing);
    expect(find.text('Decline'), findsNothing);
  });

  for (final status in [ProposalStatus.declined, ProposalStatus.expired]) {
    testWidgets('${status.name} shows the reason and no actions',
        (tester) async {
      await openDetail(
        tester,
        proposalOf(directTrade,
            accepted: {'mohamed'}, status: status, reason: 'The reason.'),
      );
      expect(find.text('The reason.'), findsOneWidget);
      expect(find.text("You: didn't answer"), findsOneWidget);
      expect(find.text('Accept'), findsNothing);
      expect(find.text('Decline'), findsNothing);
    });
  }

  testWidgets('cancelling the confirmation does not decline', (tester) async {
    await openDetail(tester, received);
    await tester.tap(find.text('Decline'));
    await tester.pumpAndSettle();
    expect(find.text('Decline this trade?'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repository.respondCalls, isEmpty);
    expect(find.text('Decline'), findsOneWidget);
  });

  testWidgets('a failed answer that was saved is not offered again',
      (tester) async {
    repository.onRespond =
        () async => throw const ProposalException('Could not reach it.');
    repository.onList = () async => [
          proposalOf(threeWayTrade, accepted: {'mohamed', 'ahmed'}),
        ];
    await openDetail(tester, received);
    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();
    expect(find.text('You: accepted'), findsOneWidget);
    expect(find.text('Accept'), findsNothing);
    expect(find.text('Could not reach it.'), findsNothing);
  });

  testWidgets('a failed answer must reload before voting again',
      (tester) async {
    repository.onRespond =
        () async => throw const ProposalException('Could not reach it.');
    repository.onList = () async => throw const ProposalException('Offline');
    await openDetail(tester, received);
    await tester.tap(find.text('Decline'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Decline trade'));
    await tester.pumpAndSettle();
    expect(find.text('Decline'), findsNothing);

    repository.onList = () async => [received];
    await tester.tap(find.text('Reload'));
    await tester.pumpAndSettle();
    expect(find.text('Decline'), findsOneWidget);
    expect(repository.respondCalls, [('p1', false)]);
  });
}
