import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trade/proposals/proposal.dart';
import 'package:trade/proposals/proposal_repository.dart';
import 'package:trade/proposals/proposals_screen.dart';

import 'fake_proposal_repository.dart';

void main() {
  late FakeProposalRepository repository;
  setUp(() => repository = FakeProposalRepository());

  Future<void> openInbox(WidgetTester tester) => tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body:
                ProposalsScreen(currentUserId: 'ahmed', repository: repository),
          ),
        ),
      ));

  testWidgets('shows loading, then empty sections', (tester) async {
    final response = Completer<List<Proposal>>();
    repository.onList = () => response.future;
    await openInbox(tester);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    response.complete([]);
    await tester.pumpAndSettle();
    expect(find.text('No proposals received yet.'), findsOneWidget);
    expect(find.text('No proposals sent yet.'), findsOneWidget);
  });

  testWidgets('an error can be retried', (tester) async {
    repository.onList = () async => throw const ProposalException('Offline');
    await openInbox(tester);
    await tester.pumpAndSettle();
    expect(find.text('Offline'), findsOneWidget);

    repository.onList = () async => [];
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Offline'), findsNothing);
    expect(find.text('No proposals sent yet.'), findsOneWidget);
  });

  testWidgets('separates sent from received and refreshes on pull',
      (tester) async {
    repository.onList = () async => [
          proposalOf(directTrade, accepted: {'mohamed'}),
          proposalOf(threeWayTrade, id: 'p2'),
        ];
    await openInbox(tester);
    await tester.pumpAndSettle();
    double y(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(find.text('Pending: needs your answer'), findsOneWidget);
    expect(y('PlayStation → Guitar'), lessThan(y('Sent')));
    expect(y('PlayStation → Guitar → Bike'), greaterThan(y('Sent')));

    repository.onList = () async => [];
    await tester.fling(find.text('Received'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(find.text('No proposals received yet.'), findsOneWidget);
  });

  testWidgets('opening a proposal and accepting updates the inbox',
      (tester) async {
    repository.onList = () async => [
          proposalOf(directTrade, accepted: {'mohamed'})
        ];
    await openInbox(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('PlayStation → Guitar'));
    await tester.pumpAndSettle();

    final agreed = proposalOf(directTrade,
        accepted: {'mohamed', 'ahmed'}, status: ProposalStatus.agreed);
    repository.onRespond = () async => agreed;
    repository.onList = () async => [agreed];
    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();
    expect(repository.respondCalls, [('p1', true)]);
    expect(find.text('You accepted the trade.'), findsOneWidget);
    expect(find.text('Accept'), findsNothing);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Agreed'), findsOneWidget);
  });
}
