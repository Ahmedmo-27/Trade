import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:trade/api.dart';
import 'package:trade/community.dart';
import 'package:trade/item_details.dart';
import 'package:trade/listing_store.dart';
import 'package:trade/proposals/api_proposal_repository.dart';
import 'package:trade/proposals/proposal_repository.dart';

Map<String, Object?> session(String token, {int expiresIn = 3600}) => {
      'access_token': token,
      'refresh_token': 'refresh-$token',
      'expires_at': DateTime.now().millisecondsSinceEpoch ~/ 1000 + expiresIn,
      'user': {'id': 'aly', 'email': 'aly@example.com', 'user_metadata': {}},
    };

http.Response json(Object? body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);

void main() {
  final requests = <http.Request>[];
  setUp(requests.clear);

  Api server(FutureOr<http.Response> Function(http.Request request) reply) =>
      Api('http://server', client: MockClient((request) async {
        requests.add(request);
        return reply(request);
      }));

  String? tokenOf(http.Request request) => request.headers['Authorization'];

  test('a sign-in is kept on the phone until signing out', () async {
    final api = server((request) => json(session('one')));
    final ids = <String?>[];
    api.users.listen((user) => ids.add(user?.id));
    await api.signIn('aly@example.com', 'secret');

    final restarted = server((request) => json([]));
    await restarted.restore();
    expect(restarted.user?.email, 'aly@example.com');
    await restarted.call('GET', '/proposals');
    expect(tokenOf(requests.last), 'Bearer one');

    await api.signOut();
    expect(ids, ['aly', null]);
    await restarted.restore();
    expect(restarted.user, isNull);
    await restarted.call('GET', '/listings');
    expect(tokenOf(requests.last), isNull);
  });

  test('requests share one refresh, because its token works once', () async {
    final api = server((request) => switch (request.url.path) {
          '/auth/login' => json(session('old', expiresIn: -5)),
          '/auth/refresh' => json(session('new')),
          _ => json([]),
        });
    await api.signIn('aly@example.com', 'secret');
    await Future.wait([
      api.call('GET', '/listings'),
      api.call('GET', '/proposals'),
      api.call('GET', '/favorites'),
    ]);
    expect(requests.where((r) => r.url.path == '/auth/refresh'), hasLength(1));
    expect(requests.skip(2).map(tokenOf), everyElement('Bearer new'));
  });

  test('a refused token is refreshed and the request sent again', () async {
    final api = server((request) => switch (request.url.path) {
          '/auth/login' => json(session('old')),
          '/auth/refresh' => json(session('new')),
          _ when tokenOf(request) == 'Bearer old' =>
            json({'error': 'JWT expired', 'code': 'PGRST303'}, 401),
          _ => json(['row']),
        });
    await api.signIn('aly@example.com', 'secret');
    expect(await api.call('GET', '/listings'), ['row']);
  });

  test('only a refused refresh signs the user out', () async {
    var status = 502;
    final api = server((request) => switch (request.url.path) {
          '/auth/login' => json(session('old', expiresIn: -5)),
          '/auth/refresh' => json({'error': 'No'}, status),
          _ => json([]),
        });
    await api.signIn('aly@example.com', 'secret');
    await expectLater(
        api.call('GET', '/listings'), throwsA(isA<ApiException>()));
    expect(api.user, isNotNull);
    status = 400;
    await api.call('GET', '/listings');
    expect(api.user, isNull);
  });

  test('signing out during a refresh stays signed out', () async {
    final renewed = Completer<http.Response>();
    final api = server((request) => switch (request.url.path) {
          '/auth/login' => json(session('old', expiresIn: -5)),
          '/auth/refresh' => renewed.future,
          _ => json([]),
        });
    await api.signIn('aly@example.com', 'secret');
    final load = api.call('GET', '/listings');
    await Future<void>.delayed(Duration.zero);
    await api.signOut();
    renewed.complete(json(session('new')));
    await load;
    expect(api.user, isNull);
  });

  test('only database messages for the user are shown', () async {
    var error = {'error': 'This proposal is closed', 'code': 'PT409'};
    final repository =
        ApiProposalRepository(server((request) => json(error, 409)));
    Matcher says(String text) => throwsA(isA<ProposalException>()
        .having((exception) => exception.message, 'message', text));
    await expectLater(repository.respond('p1', accept: true),
        says('This proposal is closed'));
    error = {'error': 'relation "x"', 'code': '42P01'};
    await expectLater(repository.respond('p1', accept: true),
        says('Something went wrong. Please try again.'));
  });

  test('all pages of listings are loaded', () async {
    Map<String, Object?> row(int id) => {
          'id': '$id', 'owner_id': 'o', 'have': 'A', 'want': 'B',
          'version': 1, 'status': 'active', 'photos': [], 'specs': {},
          'created_at': '2026-12-30T00:00:00Z',
        };
    final store = ListingStore(
        server((request) => json([
              if (request.url.queryParameters['offset'] == '0')
                for (var i = 0; i < 250; i++) row(i)
              else
                row(250),
            ])),
        '');
    expect(await store.load(), hasLength(251));
  });

  testWidgets('an open chat picks up new messages and survives a lost one',
      (tester) async {
    var rows = [1];
    var online = true;
    final api = server((request) => online
        ? json([
            for (final id in rows)
              {
                'id': id, 'sender_id': 'sara', 'body': 'Message $id',
                'created_at': '2026-12-30T00:00:00Z',
              }
          ])
        : throw http.ClientException('offline'));
    final seen = <int>[];
    final chat = ApiCommunity(api, 'aly')
        .messages('p1')
        .listen((messages) => seen.add(messages.length));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(seen, [1]);
    online = false;
    await tester.pump(const Duration(seconds: 3));
    online = true;
    rows = [2, 1];
    await tester.pump(const Duration(seconds: 3));
    expect(seen, [1, 2]);

    // Another instance, as after a profile change, still updates the chat.
    rows = [3, 2, 1];
    unawaited(ApiCommunity(api, 'aly').send('p1', 'Hi'));
    await tester.pump();
    expect(seen, [1, 2, 3]);
    unawaited(chat.cancel());
    final count = requests.length;
    await tester.pump(const Duration(seconds: 10));
    expect(requests.length, count);
  });

  test('a saved profile photo follows the server', () {
    const key = '11111111-1111-4111-8111-111111111111/'
        '22222222-2222-4222-8222-222222222222';
    expect(avatarUrl('https://old.example/$key'), photoUrl(key));
    expect(avatarUrl('https://example.com/me.jpg'), 'https://example.com/me.jpg');
    expect(avatarUrl(''), '');
  });
}
