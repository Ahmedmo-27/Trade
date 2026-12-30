import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'proposal.dart';

/// The signed-in user's proposals. The screen has its own Try again button,
/// so Riverpod must not retry as well.
final proposalsProvider =
    FutureProvider.autoDispose.family<List<Proposal>, ProposalRepository>(
  (ref, repository) => repository.list(),
  retry: (_, __) => null,
);

abstract interface class ProposalRepository {
  /// Both lists are in trade order. Repeating a pending trade returns it.
  /// [cash] is the EGP the signed-in user adds, in two-person trades only.
  Future<Proposal> create(List<String> listingIds, List<int> versions,
      {int cash = 0});

  /// The signed-in user's proposals, newest first.
  Future<List<Proposal>> list();

  Future<Proposal> respond(String proposalId, {required bool accept});

  /// Accepts the offer if its creator pays [cash] EGP in total, which they
  /// must then accept or decline.
  Future<Proposal> requestCash(String proposalId, int cash);

  /// Records that the signed-in user has their item. Safe to repeat.
  Future<Proposal> confirmReceived(String proposalId);

  /// By user ID: the signed-in user's own contact, if saved, and those of
  /// traders they have agreed a trade with.
  Future<Map<String, TraderContact>> contacts();

  Future<void> saveContact(TraderContact contact);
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
