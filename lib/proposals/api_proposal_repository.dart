import '../api.dart';
import 'proposal.dart';
import 'proposal_repository.dart';

/// Proposals and contacts on the Node server.
class ApiProposalRepository implements ProposalRepository {
  ApiProposalRepository(this._api);

  final Api _api;

  // A profile change builds a new repository, which must not reload the inbox.
  @override
  bool operator ==(Object other) =>
      other is ApiProposalRepository && other._api == _api;

  @override
  int get hashCode => _api.hashCode;

  @override
  Future<Proposal> create(List<String> listingIds, List<int> versions,
          {int cash = 0}) =>
      _write('/proposals', {
        'listing_ids': listingIds,
        'versions': versions,
        if (cash > 0) 'cash': cash,
      });

  @override
  Future<Proposal> respond(String proposalId, {required bool accept}) =>
      _write('/proposals/$proposalId/respond', {'accept': accept});

  @override
  Future<Proposal> requestCash(String proposalId, int cash) =>
      _write('/proposals/$proposalId/cash', {'cash': cash});

  @override
  Future<Proposal> confirmReceived(String proposalId) =>
      _write('/proposals/$proposalId/received');

  Future<Proposal> _write(String path, [Map<String, Object>? body]) async {
    final Object? json;
    try {
      json = await _api.call('POST', path, body: body);
    } on ApiException catch (error) {
      throw ProposalException(error.isForUser
          ? error.message
          : error.status == 401
              ? 'Sign in again to continue.'
              : 'Something went wrong. Please try again.');
    } catch (_) {
      throw const ProposalException('Could not reach the server.');
    }
    return Proposal.fromJson(json as Map<String, dynamic>);
  }

  @override
  Future<Map<String, TraderContact>> contacts() async {
    final rows = await _api.call('GET', '/contacts') as List;
    return {
      for (final row in rows.cast<Map<String, dynamic>>())
        row['user_id'] as String: TraderContact(
          name: row['name'] as String,
          phone: row['phone'] as String,
        ),
    };
  }

  @override
  Future<void> saveContact(TraderContact contact) async {
    if (_api.user == null) throw const ProposalException('Sign in first');
    await _api.call('PUT', '/contacts',
        body: {'name': contact.name, 'phone': contact.phone});
    // The Account tab reads these, so an edit here must show there too.
    await _api.updateUser({
      'data': {
        ...contact.nameFields(_api.user?.metadata),
        'contact_mobile': contact.phone,
      }
    });
  }

  @override
  Future<List<Proposal>> list() async {
    final rows = await _api.call('GET', '/proposals') as List;
    return [
      for (final row in rows) Proposal.fromJson(row as Map<String, dynamic>)
    ];
  }
}
