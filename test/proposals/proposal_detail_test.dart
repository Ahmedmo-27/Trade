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

  testWidgets('accepting asks for contact details first', (tester) async {
    repository.savedContacts = {};
    repository.onRespond = () async =>
        proposalOf(threeWayTrade, accepted: {'mohamed', 'ahmed'});
    await openDetail(tester, received);
    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repository.respondCalls, isEmpty);

    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Name'), 'Ahmed');
    await tester.enterText(find.widgetWithText(TextFormField, 'Phone'), 'no');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid phone number'), findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Phone'), '+20 100 000 0000');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(repository.savedContacts['ahmed']!.phone, '+20 100 000 0000');
    expect(repository.respondCalls, [('p1', true)]);
  });

  Proposal agreed(Set<String> received) => proposalOf(directTrade,
      accepted: {'mohamed', 'ahmed'},
      status: ProposalStatus.agreed,
      received: received);

  testWidgets('an agreed trade shows contacts and completes on receipt',
      (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    repository.onConfirmReceived = () async => agreed({'mohamed', 'ahmed'});
    await openDetail(tester, agreed({'mohamed'}));
    await tester.pumpAndSettle();
    expect(find.text('Agreed'), findsOneWidget);
    expect(find.textContaining('Name of mohamed'), findsOneWidget);
    expect(find.byTooltip('Copy phone number'), findsOneWidget);

    await tester.tap(find.text('I received my item'));
    await tester.pumpAndSettle();
    expect(find.textContaining('you have Guitar'), findsOneWidget);
    await tester.tap(find.text('Yes, I have it'));
    await tester.pumpAndSettle();
    expect(find.text('Completed'), findsOneWidget);
    expect(find.textContaining('Contact each other'), findsNothing);
    expect(find.text('I received my item'), findsNothing);
  });

  testWidgets('a failed receipt that was saved is not offered again',
      (tester) async {
    repository.onConfirmReceived =
        () async => throw const ProposalException('Could not reach it.');
    repository.onList = () async => [agreed({'ahmed'})];
    await openDetail(tester, agreed({}));
    await tester.pumpAndSettle();
    await tester.tap(find.text('I received my item'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yes, I have it'));
    await tester.pumpAndSettle();
    expect(find.text('I received my item'), findsNothing);
    expect(find.text('Could not reach it.'), findsNothing);
  });

  testWidgets('a failed answer that agreed the trade clears its error',
      (tester) async {
    repository.onRespond =
        () async => throw const ProposalException('Could not reach it.');
    repository.onList = () async => [agreed({})];
    await openDetail(tester, proposalOf(directTrade, accepted: {'mohamed'}));
    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();
    expect(find.text('Could not reach it.'), findsNothing);
    expect(find.text('I received my item'), findsOneWidget);
  });
}
