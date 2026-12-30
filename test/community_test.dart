import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trade/account.dart';
import 'package:trade/community.dart';
import 'package:trade/listing.dart';
import 'package:trade/market_screen.dart';
import 'package:trade/proposals/proposal.dart';
import 'package:trade/proposals/proposal_detail_screen.dart';
import 'package:trade/proposals/proposal_repository.dart';

import 'account_flow_test.dart' show MemoryListings;
import 'fake_community.dart';
import 'proposals/fake_proposal_repository.dart';

void main() {
  late FakeCommunity community;
  setUp(() => community = FakeCommunity());

  Future<void> show(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(ProviderScope(child: MaterialApp(home: screen)));
    await tester.pumpAndSettle();
  }

  Future<void> openMarket(WidgetTester tester) => show(
      tester,
      Scaffold(
        body: MarketScreen(
          store: MemoryListings(community.userId),
          repository: FakeProposalRepository(),
          showMatches: false,
          community: community,
        ),
      ));

  Future<FakeProposalRepository> openTrade(
      WidgetTester tester, Proposal proposal) async {
    final repository = FakeProposalRepository()..onList = () async => [proposal];
    await show(
        tester,
        ProposalDetailScreen(
          proposal: proposal,
          currentUserId: 'ahmed',
          repository: repository,
          community: community,
        ));
    return repository;
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> menu(WidgetTester tester, String item) async {
    await tap(tester, find.byTooltip('Report or block'));
    await tap(tester, find.text(item));
  }

  const guitar = 'Yamaha F310 Guitar';
  final agreed = proposalOf(directTrade,
      accepted: {'ahmed', 'mohamed'}, status: ProposalStatus.agreed);

  testWidgets('a saved item appears in Saved until it is removed',
      (tester) async {
    await openMarket(tester);
    await tap(tester, find.byTooltip('Save').first);
    expect(community.saved, {'l1'});
    await tap(tester, find.text('Saved'));
    expect(find.text(guitar), findsOneWidget);
    await tap(tester, find.byTooltip('Remove from saved'));
    expect(community.saved, isEmpty);
    expect(find.text('Nothing saved'), findsOneWidget);
  });

  testWidgets('a heart that was not saved empties again', (tester) async {
    community.error = StateError('offline');
    await openMarket(tester);
    await tap(tester, find.byTooltip('Save').first);
    expect(find.textContaining('Could not save'), findsOneWidget);
    expect(find.byTooltip('Remove from saved'), findsNothing);
  });

  testWidgets('a guest signs in to save and has no report menu',
      (tester) async {
    community = FakeCommunity('');
    await openMarket(tester);
    await tap(tester, find.text(guitar).first);
    expect(find.byTooltip('Report or block'), findsNothing);
    expect(find.text('View profile'), findsNothing);
    await tap(tester, find.byTooltip('Save'));
    expect(find.text('Sign in to save items.'), findsOneWidget);
    expect(community.saved, isEmpty);
  });

  testWidgets('a listing is reported with a reason', (tester) async {
    await openMarket(tester);
    await tap(tester, find.text(guitar).first);
    await menu(tester, 'Report this trader');
    await tap(tester, find.text('Send report'));
    expect(find.text('Choose a reason'), findsOneWidget);
    expect(community.sentReports, isEmpty);
    await tap(tester, find.byType(DropdownButtonFormField<String>));
    await tap(tester, find.text('Scam or fraud').last);
    await tester.enterText(find.byType(TextFormField), ' Asked for money ');
    await tap(tester, find.text('Send report'));
    final (subject, reason, details) = community.sentReports.single;
    expect((subject.userId, subject.listingId, subject.proposalId),
        ('mohamed', 'l1', null));
    expect((reason, details), ('Scam or fraud', 'Asked for money'));
    expect(find.textContaining('Report sent'), findsOneWidget);
  });

  testWidgets('a sent report shows on the open listing', (tester) async {
    community.profiles = {'mohamed': const TraderProfile(name: 'Mohamed')};
    await openMarket(tester);
    await tap(tester, find.text(guitar).first);
    expect(find.text('View profile'), findsOneWidget);
    await menu(tester, 'Report Mohamed');
    await tap(tester, find.byType(DropdownButtonFormField<String>));
    await tap(tester, find.text('Scam or fraud').last);
    community.profiles = {
      'mohamed': const TraderProfile(name: 'Mohamed', reports: 1)
    };
    await tap(tester, find.text('Send report'));
    expect(find.text('Reported by 1 trader'), findsOneWidget);
  });

  testWidgets('blocking from a listing asks first, then leaves it',
      (tester) async {
    await openMarket(tester);
    await tap(tester, find.text(guitar).first);
    await menu(tester, 'Block this trader');
    await tap(tester, find.text('Cancel'));
    expect(community.blockedLabels, isEmpty);
    await menu(tester, 'Block this trader');
    await tap(tester, find.text('Block'));
    expect(community.blockedLabels, {'mohamed': 'Owner of $guitar'});
    expect(find.text('Item details'), findsNothing);
  });

  testWidgets('a blocked trader can be unblocked from the account',
      (tester) async {
    community.blockedLabels = {'mohamed': 'Owner of Guitar'};
    await show(tester, Scaffold(body: AccountScreen(community: community)));
    expect(find.text('Reports'), findsNothing);
    await tap(tester, find.text('Blocked traders'));
    expect(find.text('Owner of Guitar'), findsOneWidget);
    await tap(tester, find.text('Unblock'));
    expect(community.blockedLabels, isEmpty);
    expect(find.text('Nobody is blocked'), findsOneWidget);
  });

  testWidgets('messages are sent and arrive live', (tester) async {
    await openTrade(tester, proposalOf(directTrade));
    await tap(tester, find.text('Chat'));
    expect(find.text('No messages yet'), findsOneWidget);
    await tester.enterText(find.byType(TextField), ' Is it new? ');
    await tap(tester, find.byTooltip('Send'));
    expect(find.text('Is it new?'), findsOneWidget);
    expect(find.textContaining('You ·'), findsOneWidget);
    community.chat.add([
      ChatMessage(2, 'mohamed', 'Yes', DateTime.now()),
      ...community.history,
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Yes'), findsOneWidget);
    expect(find.textContaining('Mohamed ·'), findsOneWidget);
  });

  // The server sends no names with a trade, unlike directTrade.
  Proposal unnamed() => proposalOf([
        for (final p in directTrade)
          TradeParticipant(
              userId: p.userId,
              listingId: p.listingId,
              listingVersion: p.listingVersion,
              item: p.item),
      ]);

  testWidgets('chat shows the real name and opens the profile', (tester) async {
    community
      ..history = [ChatMessage(1, 'mohamed', 'Hi', DateTime.now())]
      ..profiles = {
        'mohamed': const TraderProfile(name: 'Mohamed Ali', reports: 2)
      }
      ..traderListings = [
        const Listing('l1', 'mohamed', 'Guitar', 'Any car', 1, 'active'),
        const Listing('l5', 'sara', 'Bike', 'Any car', 1, 'active'),
      ];
    await openTrade(tester, unnamed());
    expect(find.text('Mohamed Ali gives Guitar to you'), findsOneWidget);
    expect(find.text('Reported by 2 traders'), findsOneWidget);
    await tap(tester, find.text('Chat'));
    expect(find.textContaining('Mohamed Ali ·'), findsOneWidget);
    await tap(tester, find.byTooltip("View Mohamed Ali's profile"));
    expect(find.text('Trader profile'), findsOneWidget);
    expect(find.text('Reported by 2 traders'), findsOneWidget);
    expect(find.text('Bike'), findsNothing);
    await tap(tester, find.text('Guitar'));
    expect(find.text('Item details'), findsOneWidget);
  });

  testWidgets('a trade still works when names do not load', (tester) async {
    community.history = [ChatMessage(1, 'mohamed', 'Hi', DateTime.now())];
    await openTrade(tester, unnamed());
    await tap(tester, find.text('Chat'));
    expect(find.textContaining('Trader 2 ·'), findsOneWidget);
    await tap(tester, find.byTooltip("View Trader 2's profile"));
    expect(find.text('Could not load this profile'), findsOneWidget);
    community.profiles = {'mohamed': const TraderProfile(name: 'Mohamed')};
    await tap(tester, find.text('Try again'));
    expect(find.text('Mohamed'), findsOneWidget);
    expect(find.text('No reports'), findsOneWidget);
    expect(find.text('No active listings.'), findsOneWidget);
  });

  testWidgets('blocking from a listing opened on a profile leaves both',
      (tester) async {
    community
      ..profiles = {'mohamed': const TraderProfile(name: 'Mohamed')}
      ..traderListings = [
        const Listing('l1', 'mohamed', guitar, 'Any car', 1, 'active'),
      ];
    await openMarket(tester);
    await tap(tester, find.text(guitar).first);
    await tap(tester, find.text('View profile'));
    await tap(tester, find.text(guitar));
    expect(find.text('Offer a trade'), findsOneWidget);
    await menu(tester, 'Block Mohamed');
    await tap(tester, find.text('Block'));
    expect(find.text('Item details'), findsNothing);
    expect(find.text('Trader profile'), findsNothing);
  });

  testWidgets('a message that was not sent stays in the field', (tester) async {
    await openTrade(tester, proposalOf(directTrade));
    await tap(tester, find.text('Chat'));
    await tester.enterText(find.byType(TextField), 'Hello');
    community.error = StateError('offline');
    await tap(tester, find.byTooltip('Send'));
    expect(find.textContaining('Not sent.'), findsOneWidget);
    expect(find.text('Hello'), findsOneWidget);
    community.error = const ProposalException('Refused');
    await tap(tester, find.byTooltip('Send'));
    expect(find.text('Refused'), findsOneWidget);
    community.error = null;
    await tap(tester, find.byTooltip('Send'));
    expect(find.text('Refused'), findsNothing);
    expect(community.history.single.body, 'Hello');
  });

  testWidgets('a lost connection keeps the messages', (tester) async {
    community.history = [ChatMessage(1, 'mohamed', 'Hi', DateTime.now())];
    await openTrade(tester, proposalOf(directTrade));
    await tap(tester, find.text('Chat'));
    community.chat.addError(StateError('closed'));
    await tester.pumpAndSettle();
    expect(find.text('New messages are not arriving.'), findsOneWidget);
    expect(find.text('Hi'), findsOneWidget);
    await tap(tester, find.text('Reconnect'));
    expect(find.text('New messages are not arriving.'), findsNothing);
    expect(find.text('Hi'), findsOneWidget);
  });

  testWidgets('a closed proposal has a read-only chat', (tester) async {
    await openTrade(
        tester, proposalOf(directTrade, status: ProposalStatus.declined));
    await tap(tester, find.text('Chat'));
    expect(find.byType(TextField), findsNothing);
    expect(find.textContaining('closed'), findsOneWidget);
  });

  testWidgets('a three-person chat asks which trader to block',
      (tester) async {
    final repository = await openTrade(tester, proposalOf(threeWayTrade));
    await tap(tester, find.text('Chat'));
    await tap(tester, find.byTooltip('Report or block'));
    expect(find.text('Report Mohamed'), findsOneWidget);
    expect(find.text('Report Sara'), findsOneWidget);
    expect(find.textContaining('Ahmed'), findsNothing);
    // The block closes the proposal, which the screen behind has to show.
    repository.onList = () async =>
        [proposalOf(threeWayTrade, status: ProposalStatus.expired)];
    await tap(tester, find.text('Block Sara'));
    await tap(tester, find.text('Block'));
    expect(community.blockedLabels, {'sara': 'Owner of Bike'});
    expect(find.text('Trade proposal'), findsOneWidget);
    expect(find.text('Expired'), findsOneWidget);
  });

  testWidgets('a trade is marked as done from the chat', (tester) async {
    final repository = await openTrade(tester, agreed);
    expect(find.textContaining('0 of 2 done'), findsOneWidget);
    repository.onConfirmReceived = () async => proposalOf(directTrade,
        accepted: {'ahmed', 'mohamed'},
        status: ProposalStatus.agreed,
        received: {'ahmed'});
    await tap(tester, find.text('Chat'));
    await tap(tester, find.text('Mark as done'));
    await tap(tester, find.text('Yes, I have it'));
    // The status is above the Chat button, which was scrolled into view.
    await tester.drag(find.byType(ListView), const Offset(0, 1000));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 of 2 done'), findsOneWidget);
    expect(find.text('Mark as done'), findsNothing);
  });

  testWidgets('an admin reads a reported chat and removes a listing',
      (tester) async {
    community
      ..admin = true
      ..history = [ChatMessage(1, 'mohamed', 'Rude', DateTime.now())]
      ..openReports = [
        const Report(
          id: 'r1',
          reporterId: 'sara',
          reportedId: 'mohamed',
          item: 'Guitar',
          reason: 'Rude or abusive',
          details: '',
          proposalId: 'p1',
        ),
        const Report(
          id: 'r2',
          reporterId: 'sara',
          reportedId: 'mohamed',
          item: 'Fake phone',
          reason: 'Scam or fraud',
          details: 'Not real',
          listing: Listing('l9', 'mohamed', 'Fake phone', 'Car', 1, 'active'),
        ),
      ];
    await show(tester, Scaffold(body: AccountScreen(community: community)));
    await tap(tester, find.text('Reports'));
    await tap(tester, find.text('Read chat'));
    expect(find.textContaining('Reported trader ·'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, find.text('Mark reviewed').first);
    await tap(tester, find.text('Remove listing'));
    await tap(tester, find.text('Remove'));
    expect(community.reviews, [('r1', false), ('r2', true)]);
    expect(find.text('No open reports'), findsOneWidget);
  });
}
