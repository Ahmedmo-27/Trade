import 'package:trade/proposals/proposal.dart';
import 'package:trade/proposals/proposal_repository.dart';

const directTrade = [
  TradeParticipant(
      userId: 'ahmed',
      name: 'Ahmed',
      listingId: 'l2',
      listingVersion: 3,
      item: 'PlayStation'),
  TradeParticipant(
      userId: 'mohamed',
      name: 'Mohamed',
      listingId: 'l1',
      listingVersion: 1,
      item: 'Guitar'),
];

const threeWayTrade = [
  ...directTrade,
  TradeParticipant(
      userId: 'sara',
      name: 'Sara',
      listingId: 'l3',
      listingVersion: 2,
      item: 'Bike'),
];

/// A proposal where [accepted] have accepted and the first of them created it.
Proposal proposalOf(
  List<TradeParticipant> participants, {
  Set<String> accepted = const {'ahmed'},
  ProposalStatus status = ProposalStatus.pending,
  String? reason,
  String id = 'p1',
  Set<String> received = const {},
  int cash = 0,
}) =>
    Proposal(
      id: id,
      creatorId: accepted.first,
      status: status,
      statusReason: reason,
      cash: cash,
      participants: [
        for (final p in participants)
          TradeParticipant(
            userId: p.userId,
            name: p.name,
            listingId: p.listingId,
            listingVersion: p.listingVersion,
            item: p.item,
            decision: accepted.contains(p.userId)
                ? Decision.accepted
                : Decision.pending,
            details: p.details,
            receivedAt:
                received.contains(p.userId) ? DateTime(2026, 12, 29) : null,
          ),
      ],
    );

class FakeProposalRepository implements ProposalRepository {
  final createCalls = <(List<String>, List<int>)>[];
  final createCash = <int>[];
  final cashCalls = <(String, int)>[];
  final respondCalls = <(String, bool)>[];

  Future<Proposal> Function() onCreate = () async => proposalOf(directTrade);
  Future<Proposal> Function() onRespond =
      () async => throw StateError('unexpected respond');
  Future<List<Proposal>> Function() onList = () async => [];

  @override
  Future<Proposal> create(List<String> listingIds, List<int> versions,
      {int cash = 0}) {
    createCash.add(cash);
    createCalls.add((listingIds, versions));
    return onCreate();
  }

  Future<Proposal> Function() onRequestCash =
      () async => throw StateError('unexpected cash request');

  @override
  Future<Proposal> requestCash(String proposalId, int cash) {
    cashCalls.add((proposalId, cash));
    return onRequestCash();
  }

  /// The IDs used across these tests, so only contact tests see the prompt.
  Map<String, TraderContact> savedContacts = {
    for (final id in ['ahmed', 'mohamed', 'sara', 'A', 'B', 'C'])
      id: TraderContact(name: 'Name of $id', phone: '01000000000'),
  };
  Future<Proposal> Function() onConfirmReceived =
      () async => throw StateError('unexpected receipt');

  @override
  Future<Proposal> confirmReceived(String proposalId) => onConfirmReceived();

  @override
  Future<Map<String, TraderContact>> contacts() async => savedContacts;

  @override
  Future<void> saveContact(TraderContact contact) async =>
      savedContacts = {...savedContacts, 'ahmed': contact};

  @override
  Future<List<Proposal>> list() => onList();

  @override
  Future<Proposal> respond(String proposalId, {required bool accept}) {
    respondCalls.add((proposalId, accept));
    return onRespond();
  }
}
