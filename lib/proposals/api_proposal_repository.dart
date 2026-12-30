import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'proposal.dart';
import 'proposal_repository.dart';

/// Use the same database transactions on a phone and in the emulator.
/// SERVER_URL selects the team's Node proxy. Without it, use Supabase RPC.
class SupabaseProposalRepository implements ProposalRepository {
  SupabaseProposalRepository(this._supabase);

  static const _serverUrl = String.fromEnvironment('SERVER_URL');
  static const _timeout = Duration(seconds: 15);

  final SupabaseClient _supabase;

  // A session refresh builds a new repository, which must not reload the inbox.
  @override
  bool operator ==(Object other) =>
      other is SupabaseProposalRepository && other._supabase == _supabase;

  @override
  int get hashCode => _supabase.hashCode;

  @override
  Future<Proposal> create(List<String> listingIds, List<int> versions,
          {int cash = 0}) =>
      _write('create_proposal', '/proposals', {
        'listing_ids': listingIds,
        'versions': versions,
        if (cash > 0) 'cash': cash,
      });

  @override
  Future<Proposal> respond(String proposalId, {required bool accept}) =>
      _write('respond_to_proposal', '/proposals/$proposalId/respond', {
        'proposal_id': proposalId,
        'accept': accept,
      });

  Future<Proposal> _write(
    String function,
    String path,
    Map<String, Object> params,
  ) async {
    // Never replay a failed write on the alternate transport.
    if (_serverUrl.isNotEmpty) {
      final body = Map<String, Object>.of(params)..remove('proposal_id');
      return _post(path, body);
    }
    return _rpc(function, params);
  }

  Future<Proposal> _rpc(String function, Map<String, Object> params) async {
    try {
      final data = await _supabase.rpc(function, params: params).timeout(_timeout);
      return Proposal.fromJson(data as Map<String, dynamic>);
    } on PostgrestException catch (error) {
      if (error.code?.startsWith('PT') == true) {
        throw ProposalException(error.message);
      }
      throw const ProposalException('Unable to save the proposal. Refresh and try again.');
    }
  }

  // The Node proxy has no route for these, so they go direct.
  @override
  Future<Proposal> requestCash(String proposalId, int cash) =>
      _rpc('request_cash', {'proposal_id': proposalId, 'cash': cash});
  @override
  Future<Proposal> confirmReceived(String proposalId) =>
      _rpc('confirm_received', {'proposal_id': proposalId});

  @override
  Future<Map<String, TraderContact>> contacts() async {
    final rows =
        await _supabase.from('trader_contacts').select().timeout(_timeout);
    return {
      for (final row in rows)
        row['user_id'] as String: TraderContact(
          name: row['name'] as String,
          phone: row['phone'] as String,
        ),
    };
  }

  @override
  Future<void> saveContact(TraderContact contact) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) throw const ProposalException('Sign in first');
    await _supabase.from('trader_contacts').upsert({
      'user_id': userId,
      'name': contact.name,
      'phone': contact.phone,
    }).timeout(_timeout);
    // The Account tab reads these, so an edit here must show there too.
    await _supabase.auth
        .updateUser(UserAttributes(data: {
          ...contact.nameFields(_supabase.auth.currentUser?.userMetadata),
          'contact_mobile': contact.phone,
        }))
        .timeout(_timeout);
  }

  @override
  Future<List<Proposal>> list() async {
    final rows = await _supabase
        .from('proposals')
        .select('*, participants:app_proposal_participants(*)')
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
