import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trade/proposals/proposal.dart';
import 'package:trade/proposals/proposal_preview_screen.dart';
import 'package:trade/proposals/proposal_repository.dart';

import 'fake_proposal_repository.dart';

void main() {
  late FakeProposalRepository repository;
  setUp(() => repository = FakeProposalRepository());

  Future<void> openPreview(
      WidgetTester tester, List<TradeParticipant> participants) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => ProposalPreviewScreen(
              participants: participants,
              currentUserId: 'ahmed',
              repository: repository,
            ),
          )),
          child: const Text('Open match'),
        ),
      ),
    ));
    await tester.tap(find.text('Open match'));
    await tester.pumpAndSettle();
  }

  testWidgets('direct match: a double tap on Confirm creates once',
      (tester) async {
    final response = Completer<Proposal>();
    repository.onCreate = () => response.future;
    await openPreview(tester, directTrade);
    expect(find.text('You give PlayStation to Mohamed'), findsOneWidget);
    expect(find.text('Mohamed gives Guitar to you'), findsOneWidget);

    // No pump between the taps, so the button is still drawn as enabled.
    await tester.tap(find.text('Confirm'));
    await tester.tap(find.text('Confirm'));
    await tester.pump();
    expect(repository.createCalls, hasLength(1));
    expect(repository.createCalls.single.$1, ['l2', 'l1']);
    expect(repository.createCalls.single.$2, [3, 1]);

    response.complete(proposalOf(directTrade));
    await tester.pumpAndSettle();
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Accept'), findsNothing);
  });

  testWidgets('three-way match lists every transfer in order', (tester) async {
    await openPreview(tester, threeWayTrade);
    expect(find.text('You give PlayStation to Mohamed'), findsOneWidget);
    expect(find.text('Mohamed gives Guitar to Sara'), findsOneWidget);
    expect(find.text('Sara gives Bike to you'), findsOneWidget);

    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(repository.createCalls.single.$1, ['l2', 'l1', 'l3']);
    expect(repository.createCalls.single.$2, [3, 1, 2]);
  });

  testWidgets('cash can be added to a two-person offer only', (tester) async {
    repository.onCreate = () async => proposalOf(directTrade, cash: 500);
    await openPreview(tester, directTrade);
    await tester.enterText(find.byType(TextFormField), '500');
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(repository.createCash, [500]);
    expect(find.text('You pay 500 EGP extra'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await openPreview(tester, threeWayTrade);
    expect(find.byType(TextFormField), findsNothing);
  });

  testWidgets('Cancel makes no call', (tester) async {
    await openPreview(tester, directTrade);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Open match'), findsOneWidget);
    expect(repository.createCalls, isEmpty);
  });

  testWidgets('a failure is shown and can be retried', (tester) async {
    repository.onCreate =
        () async => throw const ProposalException('A listing has changed.');
    await openPreview(tester, directTrade);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(find.text('A listing has changed.'), findsOneWidget);

    await tester.tap(find.text('Confirm'));
    expect(repository.createCalls, hasLength(2));
    await tester.pumpAndSettle();
  });

  testWidgets('a trade someone else already proposed asks for an answer',
      (tester) async {
    repository.onCreate =
        () async => proposalOf(directTrade, accepted: {'mohamed'});
    await openPreview(tester, directTrade);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(find.text('Accept'), findsOneWidget);
    expect(find.text('Decline'), findsOneWidget);
  });

  testWidgets('without contact details, cancelling the prompt sends nothing',
      (tester) async {
    repository.savedContacts = {};
    await openPreview(tester, directTrade);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(find.text('Your contact details'), findsOneWidget);
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    expect(repository.createCalls, isEmpty);
    expect(find.text('Confirm'), findsOneWidget);
  });
}
