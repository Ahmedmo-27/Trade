import 'proposal.dart';

abstract interface class ProposalRepository {
  /// Both lists are in trade order. Repeating a pending trade returns it.
  Future<Proposal> create(List<String> listingIds, List<int> versions);

  /// The signed-in user's proposals, newest first.
  Future<List<Proposal>> list();

  Future<Proposal> respond(String proposalId, {required bool accept});
}

/// Carries a message that is safe to show to the user.
class ProposalException implements Exception {
  const ProposalException(this.message);

  final String message;

  @override
  String toString() => message;
}

String proposalErrorMessage(Object error) => error is ProposalException
    ? error.message
    : 'Something went wrong. Please try again.';
