import 'package:flutter/material.dart';

import 'proposal.dart';

/// Lists who gives what to whom, highlighting the signed-in user's transfers.
class TransferList extends StatelessWidget {
  const TransferList({
    super.key,
    required this.participants,
    required this.currentUserId,
    this.status,
  });

  final List<TradeParticipant> participants;
  final String currentUserId;

  /// Null before the trade is proposed, when there are no decisions to show.
  final ProposalStatus? status;

  String _name(int index) => participants[index].name ?? 'Trader ${index + 1}';

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        for (final (index, giver) in participants.indexed)
          _transfer(index, giver, (index + 1) % participants.length, colors),
      ],
    );
  }

  Widget _transfer(
    int index,
    TradeParticipant giver,
    int next,
    ColorScheme colors,
  ) {
    final gives = giver.userId == currentUserId;
    final receives = participants[next].userId == currentUserId;
    final title = gives
        ? 'You give ${giver.item} to ${_name(next)}'
        : '${_name(index)} gives ${giver.item} to '
            '${receives ? 'you' : _name(next)}';
    return Card(
      color: gives || receives ? colors.primaryContainer : null,
      child: ListTile(
        leading: Icon(gives
            ? Icons.arrow_upward
            : receives
                ? Icons.arrow_downward
                : Icons.swap_horiz),
        title: Text(title),
        subtitle: status != null
            ? Text('${gives ? 'You' : _name(index)}: '
                '${_decisionLabel(giver.decision)}')
            : null,
      ),
    );
  }

  String _decisionLabel(Decision decision) => switch (decision) {
        Decision.pending => status == ProposalStatus.pending
            ? 'waiting for an answer'
            : "didn't answer",
        Decision.accepted => 'accepted',
        Decision.declined => 'declined',
      };
}
