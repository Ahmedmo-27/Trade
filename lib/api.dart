import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Where the Node server runs, from client.json.
const serverUrl = String.fromEnvironment('SERVER_URL');

/// The server's answer to a request it refused.
class ApiException implements Exception {
  const ApiException(this.message, {this.status = 400, this.code});

  final String message;
  final int status;
  final String? code;

  /// The database functions raise PT codes with messages for the user.
  bool get isForUser => code?.startsWith('PT') ?? false;

  @override
  String toString() => message;
}

class AppUser {
  const AppUser({
    required this.id,
    this.email,
    this.newEmail,
    this.phone,
    this.metadata = const {},
  });

  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
        id: json['id'] as String,
        email: json['email'] as String?,
        newEmail: json['new_email'] as String?,
        phone: json['phone'] as String?,
        metadata: json['user_metadata'] as Map<String, dynamic>? ?? const {},
      );

  final String id;
  final String? email;

  /// Set while a changed email still needs confirming.
  final String? newEmail;
  final String? phone;
  final Map<String, dynamic> metadata;
}

/// Talks to the Node server and keeps the user signed in on this phone.
class Api {
  Api(this.baseUrl, {http.Client? client}) : _http = client ?? http.Client();

  static const _storageKey = 'session';
  static const _timeout = Duration(seconds: 15);

  final String baseUrl;
  final http.Client _http;
  final _users = StreamController<AppUser?>.broadcast();

  /// The last sign-in reply: both tokens, expires_at and the user.
  Map<String, dynamic>? _session;
  Future<void>? _refreshing;

  AppUser? get user => switch (_session?['user']) {
        final Map<String, dynamic> json => AppUser.fromJson(json),
        _ => null,
      };

  /// The user after each sign-in, sign-out and profile change.
  Stream<AppUser?> get users => _users.stream;

  /// Restores the saved sign-in. Call once, before the first request.
  Future<void> restore() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      _session = jsonDecode(prefs.getString(_storageKey) ?? 'null')
          as Map<String, dynamic>?;
    } catch (_) {
      // Unreadable: the user signs in again.
    }
  }

  Future<void> _setSession(Map<String, dynamic>? session) async {
    _session = session;
    _users.add(user);
    final prefs = await SharedPreferences.getInstance();
    if (session == null) {
      await prefs.remove(_storageKey);
    } else {
      await prefs.setString(_storageKey, jsonEncode(session));
    }
  }

  Future<Object?> _send(
    String method,
    String path, {
    Object? body,
    String? token,
    Duration timeout = _timeout,
  }) async {
    final request = http.Request(method, Uri.parse('$baseUrl$path'));
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    if (body is Uint8List) {
      request.bodyBytes = body;
    } else if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final response = await _http
        .send(request)
        .then(http.Response.fromStream)
        .timeout(timeout);
    final json = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode < 300) return json;
    final error = json as Map<String, dynamic>;
    throw ApiException(
      error['error'] as String? ?? 'Something went wrong. Please try again.',
      status: response.statusCode,
      code: error['code']?.toString(),
    );
  }

  /// Sends a request as the signed-in user, or as a guest without one.
  Future<Object?> call(
    String method,
    String path, {
    Object? body,
    Duration timeout = _timeout,
  }) async {
    if (_expiresSoon) await _refresh();
    final token = _session?['access_token'] as String?;
    try {
      return await _send(method, path,
          body: body, token: token, timeout: timeout);
    } on ApiException catch (error) {
      if (error.status != 401 || token == null || error.isForUser) rethrow;
      // The token was refused before anything ran, so sending again is safe.
      if (_session?['access_token'] == token) await _refresh();
      final next = _session?['access_token'] as String?;
      if (next == null) rethrow;
      return _send(method, path, body: body, token: next, timeout: timeout);
    }
  }

  bool get _expiresSoon => switch (_session?['expires_at']) {
        final int seconds => DateTime.now()
            .add(const Duration(minutes: 1))
            .isAfter(DateTime.fromMillisecondsSinceEpoch(seconds * 1000)),
        _ => false,
      };

  // A refresh token works once, so requests that need one share it.
  Future<void> _refresh() =>
      _refreshing ??= _renew().whenComplete(() => _refreshing = null);

  Future<void> _renew() async {
    final old = _session;
    if (old == null) return;
    Map<String, dynamic>? next;
    try {
      next = await _send('POST', '/auth/refresh',
              body: {'refresh_token': old['refresh_token']})
          as Map<String, dynamic>;
    } on ApiException catch (error) {
      // Only a refused token ends the session. A server fault does not.
      if (![400, 401, 403].contains(error.status)) rethrow;
    }
    // The user may have signed out or changed account meanwhile.
    if (identical(_session, old)) await _setSession(next);
  }

  Future<void> signIn(String email, String password) async {
    await _setSession(await _send('POST', '/auth/login',
        body: {'email': email, 'password': password}) as Map<String, dynamic>);
  }

  /// Returns false while the email still needs confirming.
  Future<bool> signUp(
      String email, String password, Map<String, String> data) async {
    final reply = await _send('POST', '/auth/signup',
            body: {'email': email, 'password': password, 'data': data})
        as Map<String, dynamic>;
    if (reply['access_token'] == null) return false;
    await _setSession(reply);
    return true;
  }

  /// Signs out on this phone, even when the server cannot be reached.
  Future<void> signOut() async {
    final token = _session?['access_token'] as String?;
    await _setSession(null);
    if (token == null) return;
    try {
      await _send('POST', '/auth/logout',
          token: token, timeout: const Duration(seconds: 5));
    } catch (_) {
      // The token runs out by itself within the hour.
    }
  }

  Future<AppUser> _storeUser(Object? json) async {
    final session = _session;
    final changed = json as Map<String, dynamic>;
    if (session != null && user?.id == changed['id']) {
      await _setSession({...session, 'user': changed});
    }
    return AppUser.fromJson(changed);
  }

  /// Reads the account again, for example after an email was confirmed.
  Future<AppUser> reloadUser() async =>
      _storeUser(await call('GET', '/auth/user'));

  /// Changes some of email, password, current_password and data.
  Future<AppUser> updateUser(Map<String, Object?> changes) async =>
      _storeUser(await call('PUT', '/auth/user', body: changes));
}
