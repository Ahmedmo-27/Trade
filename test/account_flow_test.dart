import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trade/item_details.dart';
import 'package:trade/listing.dart';
import 'package:trade/listing_store.dart';
import 'package:trade/login.dart';
import 'package:trade/main.dart';
import 'package:trade/market_screen.dart';
import 'package:trade/proposals/proposals_screen.dart';

import 'listing_form_helper.dart';
import 'proposals/fake_proposal_repository.dart';

User account(String id) => User(
      id: id,
      email: '$id@example.com',
      appMetadata: const {},
      userMetadata: null,
      aud: 'authenticated',
      createdAt: '2026-12-23T10:00:00Z',
    );

class MemoryListings implements Listings {
  MemoryListings(this.userId);

  @override
  final String userId;

  final rows = [
    const Listing('l1', 'mohamed', 'Yamaha F310 Guitar', 'Any gaming item', 1,
        'active',
        details: ItemDetails(category: 'Musical instruments'),
        wantCategory: 'Gaming'),
  ];

  @override
  Future<List<Listing>> load() async => List.of(rows);

  @override
  Future<void> publish(ListingDraft draft) async {
    rows.add(Listing('l2', userId, draft.have, draft.want, 3, 'active',
        details: draft.details,
        wantCategory: draft.wantCategory,
        wantItem: draft.wantItem,
        minCondition: draft.minCondition));
  }

  @override
  Future<void> edit(Listing row, ListingDraft draft) async {
    rows[rows.indexOf(row)] =
        Listing(row.id, row.owner, draft.have, draft.want, row.version + 1, row.status);
  }

  @override
  Future<void> withdraw(Listing row) async {
    rows.remove(row);
  }

  @override
  Future<String> uploadPhoto(Uint8List bytes) async => 'photo';
}

void main() {
  testWidgets('email confirmation returns to login without a password', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Login(authenticate: (email, password, register) async {
        expect(register, isTrue);
        expect(email, 'aly@example.com');
        return false;
      }),
    ));
    await tester.tap(find.text('Create a Trade account'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'aly@example.com');
    for (final label in ['Password', 'Confirm password']) {
      await tester.enterText(
          find.widgetWithText(TextFormField, label), 'sample-password');
    }
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Check your email'), findsOneWidget);
    expect(find.text('aly@example.com'), findsOneWidget);
    expect(find.text('sample-password'), findsNothing);
  });

  testWidgets('publish, match, propose, expire session and switch users', (tester) async {
    final sessions = StreamController<User?>();
    addTearDown(sessions.close);
    final repository = FakeProposalRepository();
    final stores = <String, MemoryListings>{};
    await tester.pumpWidget(AccountGate(
      initialUser: account('ahmed'),
      users: sessions.stream,
      signedIn: (user) {
        final store = stores.putIfAbsent(user.id, () => MemoryListings(user.id));
        return TradeApp(
          email: user.email,
          onLogout: () async => sessions.add(null),
          pages: [
            for (final matching in [false, true])
              MarketScreen(
                key: ValueKey(matching),
                store: store,
                repository: repository,
                showMatches: matching,
                pick: pickOne,
              ),
            ProposalsScreen(currentUserId: user.id, repository: repository),
          ],
        );
      },
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New listing'));
    await tester.pumpAndSettle();
    await fillListing(tester,
        have: 'PlayStation',
        category: 'Gaming',
        wantCategory: 'Musical instruments',
        wantItem: 'Guitar');
    await tester.tap(find.text('Publish'));
    await tester.pumpAndSettle();
    expect(find.text('PlayStation for Guitar'), findsOneWidget);
    await tester.tap(find.text('Matches'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Direct exchange'));
    await tester.pumpAndSettle();
    expect(repository.createCalls, isEmpty);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(repository.createCalls.single.$1, ['l2', 'l1']);
    expect(repository.createCalls.single.$2, [3, 1]);
    expect(find.text('Trade proposal'), findsOneWidget);

    sessions.add(null);
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Trade proposal', skipOffstage: false), findsNothing);
    sessions.add(account('sara'));
    await tester.pumpAndSettle();
    expect(find.text('sara@example.com'), findsOneWidget);
    expect(find.text('PlayStation for Guitar'), findsNothing);
    expect(Navigator.of(tester.element(find.byType(Scaffold))).canPop(), isFalse);
    await tester.tap(find.byTooltip('Sign out'));
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
  });
}
