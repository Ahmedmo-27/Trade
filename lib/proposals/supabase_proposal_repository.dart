import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'proposal.dart';
import 'proposal_repository.dart';

/// Reads from Supabase and sends writes through the Node.js server.
class SupabaseProposalRepository implements ProposalRepository {
  SupabaseProposalRepository(this._supabase);

  // 10.0.2.2 is the development computer as seen from the Android emulator.
  static const _serverUrl = String.fromEnvironment('SERVER_URL',
      defaultValue: 'http://10.0.2.2:3000');
  static const _timeout = Duration(seconds: 15);

  final SupabaseClient _supabase;

  @override
  Future<Proposal> create(List<String> listingIds, List<int> versions) =>
      _post('/proposals', {'listing_ids': listingIds, 'versions': versions});

  @override
  Future<Proposal> respond(String proposalId, {required bool accept}) =>
      _post('/proposals/$proposalId/respond', {'accept': accept});

  @override
  Future<List<Proposal>> list() async {
    final rows = await _supabase
        .from('proposals')
        .select('*, participants:proposal_participants(*)')
        .order('created_at')
        .order('position', ascending: true, referencedTable: 'participants')
        .timeout(_timeout);
    return rows.map(Proposal.fromJson).toList();
  }

  Future<Proposal> _post(String path, Map<String, Object> body) async {
    final token = _supabase.auth.currentSession?.accessToken;
    if (token == null) throw const ProposalException('Sign in first');

    final http.Response response;
    try {
      response = await http
          .post(
            Uri.parse('$_serverUrl$path'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(_timeout);
    } catch (_) {
      throw const ProposalException('Could not reach the server.');
    }

    final Object? json;
    try {
      json = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const ProposalException('The server sent an unexpected reply.');
    }
    if (response.statusCode == 200) {
      return Proposal.fromJson(json as Map<String, dynamic>);
    }
    throw ProposalException(switch (json) {
      // The database functions raise PT codes with messages for the user.
      {'code': final String code, 'error': final String message}
          when code.startsWith('PT') =>
        message,
      _ when response.statusCode == 401 => 'Sign in again to continue.',
      _ => 'Something went wrong. Please try again.',
    });
  }
}
