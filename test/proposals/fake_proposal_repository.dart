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
}) =>
    Proposal(
      id: id,
      creatorId: accepted.first,
      status: status,
      statusReason: reason,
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
          ),
      ],
    );

class FakeProposalRepository implements ProposalRepository {
  final createCalls = <(List<String>, List<int>)>[];
  final respondCalls = <(String, bool)>[];

  Future<Proposal> Function() onCreate = () async => proposalOf(directTrade);
  Future<Proposal> Function() onRespond =
      () async => throw StateError('unexpected respond');
  Future<List<Proposal>> Function() onList = () async => [];

  @override
  Future<Proposal> create(List<String> listingIds, List<int> versions) {
    createCalls.add((listingIds, versions));
    return onCreate();
  }

  @override
  Future<List<Proposal>> list() => onList();

  @override
  Future<Proposal> respond(String proposalId, {required bool accept}) {
    respondCalls.add((proposalId, accept));
    return onRespond();
  }
}
