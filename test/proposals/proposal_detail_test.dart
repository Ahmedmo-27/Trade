import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trade/proposals/proposal.dart';
import 'package:trade/proposals/proposal_detail_screen.dart';
import 'package:trade/proposals/proposal_repository.dart';
import 'package:trade/proposals/trader_contacts.dart';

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

  testWidgets('the listing owner can ask for more cash', (tester) async {
    repository.onRequestCash = () async => Proposal(
          id: 'p1',
          creatorId: 'mohamed',
          status: ProposalStatus.pending,
          cash: 500,
          participants: proposalOf(directTrade).participants,
        );
    await openDetail(
        tester, proposalOf(directTrade, accepted: {'mohamed'}, cash: 200));
    expect(find.text('You get 200 EGP extra'), findsOneWidget);
    await tester.tap(find.text('Ask for cash'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '200');
    await tester.tap(find.text('Send request'));
    await tester.pumpAndSettle();
    expect(find.text('Enter more than 200 EGP'), findsOneWidget);
    expect(repository.cashCalls, isEmpty);

    await tester.enterText(find.byType(TextFormField), '500');
    await tester.tap(find.text('Send request'));
    await tester.pumpAndSettle();
    expect(repository.cashCalls, [('p1', 500)]);
    expect(find.text('You get 500 EGP extra'), findsOneWidget);
    expect(find.text('You asked for this amount.'), findsOneWidget);
    expect(find.text('Accept'), findsNothing);
  });

  testWidgets('asking for cash needs contact details first', (tester) async {
    repository.savedContacts = {};
    await openDetail(tester, proposalOf(directTrade, accepted: {'mohamed'}));
    await tester.tap(find.text('Ask for cash'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '500');
    await tester.tap(find.text('Send request'));
    await tester.pumpAndSettle();
    expect(find.text('Your contact details'), findsOneWidget);
    expect(repository.cashCalls, isEmpty);
  });

  testWidgets('the creator accepts or declines the requested cash',
      (tester) async {
    final asked = Proposal(
      id: 'p1',
      creatorId: 'ahmed',
      status: ProposalStatus.pending,
      cash: 500,
      participants: proposalOf(directTrade, accepted: {'mohamed'}).participants,
    );
    repository.onRespond = () async => proposalOf(directTrade,
        accepted: {'ahmed', 'mohamed'},
        status: ProposalStatus.agreed,
        cash: 500);
    await openDetail(tester, asked);
    expect(find.text('You pay 500 EGP extra'), findsOneWidget);
    expect(
        find.text('The other trader asked for this amount.'), findsOneWidget);
    expect(find.text('Ask for cash'), findsNothing);
    expect(find.text('Decline'), findsOneWidget);
    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();
    expect(repository.respondCalls, [('p1', true)]);
  });

  testWidgets('a three-way trade has no cash request', (tester) async {
    await openDetail(tester, received);
    expect(find.text('Ask for cash'), findsNothing);
  });

  test('mobile numbers become WhatsApp numbers', () {
    for (final (typed, number) in [
      ('01012345678', '201012345678'),
      ('0101 234-5678', '201012345678'),
      ('+20 101 234 5678', '201012345678'),
      ('+20 0101 234 5678', '201012345678'),
      ('00201012345678', '201012345678'),
      ('201012345678', '201012345678'),
      ('+44 7700 900001', '447700900001'),
      ('', null),
      ('000 0000 0002', null),
      ('0101234567', null),
      ('01312345678', null),
      ('0223456789', null),
      ('7700900001', null),
    ]) {
      expect(whatsAppNumber(typed), number, reason: typed);
    }
  });

  testWidgets('accepting asks for contact details first', (tester) async {
    // An unusable number counts as missing.
    repository.savedContacts = {
      'ahmed': const TraderContact(name: 'Ahmed', phone: '000 0000 0001'),
    };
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
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your last name'), findsOneWidget);
    expect(find.textContaining('Enter a mobile number'), findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Last name'), 'Ali');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Mobile number (WhatsApp)'),
        '+20 100 000 0000');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(repository.savedContacts['ahmed']!.phone, '+20 100 000 0000');
    expect(repository.savedContacts['ahmed']!.name, 'Ahmed Ali');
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

    // Only the other trader gets the button.
    String? opened;
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      opened = (call.arguments as Map)['url'] as String?;
      return false;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.tap(find.text('Message on WhatsApp'));
    await tester.pumpAndSettle();
    expect(opened, startsWith('https://wa.me/201000000000?text=Hi'));
    expect(find.textContaining('Could not open WhatsApp'), findsOneWidget);

    await tester.tap(find.text('Mark as done'));
    await tester.pumpAndSettle();
    expect(find.textContaining('you have Guitar'), findsOneWidget);
    await tester.tap(find.text('Yes, I have it'));
    await tester.pumpAndSettle();
    expect(find.text('Done'), findsOneWidget);
    expect(find.textContaining('Contact each other'), findsNothing);
    expect(find.text('Mark as done'), findsNothing);
  });

  testWidgets('a failed receipt that was saved is not offered again',
      (tester) async {
    repository.onConfirmReceived =
        () async => throw const ProposalException('Could not reach it.');
    repository.onList = () async => [agreed({'ahmed'})];
    await openDetail(tester, agreed({}));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark as done'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yes, I have it'));
    await tester.pumpAndSettle();
    expect(find.text('Mark as done'), findsNothing);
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
    expect(find.text('Mark as done'), findsOneWidget);
  });
}
