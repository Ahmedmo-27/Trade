import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../brand_widgets.dart';
import '../community.dart';
import '../listing_detail_screen.dart';
import 'proposal.dart';

/// Shows who gives what to whom as a closed loop, like the logo, highlighting
/// the signed-in user's transfers.
class TransferList extends StatelessWidget {
  const TransferList({
    super.key,
    required this.participants,
    required this.currentUserId,
    this.status,
    this.community,
    this.opensItems = true,
  });

  final List<TradeParticipant> participants;
  final String currentUserId;

  /// Null before the trade is proposed, when there are no decisions to show.
  final ProposalStatus? status;

  /// Looks up the traders' names. Null shows their positions instead.
  final Community? community;

  /// Whether tapping a transfer shows its item. Off where a tap means something
  /// else.
  final bool opensItems;

  @override
  Widget build(BuildContext context) {
    final community = this.community;
    if (community == null) return _list(context, (_) => null);
    return Consumer(
      builder: (context, ref, _) => _list(context,
          (id) => ref.watch(traderProvider((community, id))).value?.name),
    );
  }

  Widget _list(BuildContext context, String? Function(String userId) find) {
    // Not looked up for the user, who is always "you".
    final names = [
      for (final (index, trader) in participants.indexed)
        trader.userId == currentUserId
            ? 'You'
            : find(trader.userId) ?? trader.name ?? 'Trader ${index + 1}',
    ];
    final theme = Theme.of(context);
    return Column(
      children: [
        for (final (index, giver) in participants.indexed)
          _transfer(context, index, giver, (index + 1) % participants.length,
              names, theme),
      ],
    );
  }

  void _openItem(BuildContext context, TradeParticipant giver) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) =>
          ListingDetailScreen(item: giver.item, details: giver.details),
    ));
  }

  Widget _transfer(
    BuildContext context,
    int index,
    TradeParticipant giver,
    int next,
    List<String> names,
    ThemeData theme,
  ) {
    final colors = theme.colorScheme;
    final canOpen = opensItems && !giver.details.isEmpty;
    final gives = giver.userId == currentUserId;
    final receives = participants[next].userId == currentUserId;
    final (icon, nodeColor, onNode) = gives
        ? (Icons.arrow_upward, colors.primary, colors.onPrimary)
        : receives
            ? (
                Icons.arrow_downward,
                colors.tertiaryContainer,
                colors.onTertiaryContainer
              )
            : (
                Icons.swap_horiz,
                colors.surfaceContainerHighest,
                colors.onSurfaceVariant
              );
    return CustomPaint(
      painter: _LoopPainter(
        first: index == 0,
        last: index == participants.length - 1,
        forward: colors.primary,
        back: colors.tertiaryContainer,
      ),
      child: Row(
        children: [
          const SizedBox(width: _LoopPainter.nodeX - _LoopPainter.nodeSize / 2),
          HexIcon(icon,
              size: _LoopPainter.nodeSize,
              background: nodeColor,
              foreground: onNode),
          const SizedBox(width: 12),
          Expanded(
            child: Card(
              margin: const EdgeInsets.symmetric(vertical: 6),
              color: gives || receives ? colors.primaryContainer : null,
              child: InkWell(
                onTap: canOpen ? () => _openItem(context, giver) : null,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 6,
                    children: [
                      Text.rich(
                        TextSpan(
                          text: gives ? 'You give ' : '${names[index]} gives ',
                          children: [
                            TextSpan(
                              text: giver.item,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w800),
                            ),
                            TextSpan(
                                text: ' to ${receives ? 'you' : names[next]}'),
                          ],
                        ),
                        style: theme.textTheme.bodyLarge,
                      ),
                      if (giver.details.summary.isNotEmpty)
                        Text(giver.details.summary,
                            style: theme.textTheme.bodyMedium),
                      if (canOpen)
                        Text('View item',
                            style: theme.textTheme.labelLarge
                                ?.copyWith(color: colors.primary)),
                      if (status != null)
                        Row(
                          spacing: 6,
                          children: [
                            Icon(_decisionIcon(giver.decision),
                                size: 16, color: colors.onSurfaceVariant),
                            Expanded(
                              child: Text(
                                '${names[index]}: '
                                '${_decisionLabel(giver.decision)}',
                                style: theme.textTheme.bodyMedium
                                    ?.copyWith(color: colors.onSurfaceVariant),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  IconData _decisionIcon(Decision decision) => switch (decision) {
        Decision.pending => Icons.schedule,
        Decision.accepted => Icons.check_circle,
        Decision.declined => Icons.cancel,
      };

  String _decisionLabel(Decision decision) => switch (decision) {
        Decision.pending => status == ProposalStatus.pending
            ? 'waiting for an answer'
            : "didn't answer",
        Decision.accepted => 'accepted',
        Decision.declined => 'declined',
      };
}

/// Draws one row's part of the loop: down through the nodes, then back up the
/// left side from the last to the first.
class _LoopPainter extends CustomPainter {
  const _LoopPainter({
    required this.first,
    required this.last,
    required this.forward,
    required this.back,
  });

  static const nodeX = 40.0;
  static const nodeSize = 44.0;
  static const _backX = 4.0;
  static const _corner = Radius.circular(12);

  final bool first;
  final bool last;
  final Color forward;
  final Color back;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.height / 2;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final backPath = Path();
    if (first) {
      const tip = nodeX - nodeSize / 2 - 2;
      backPath
        ..moveTo(_backX, size.height)
        ..lineTo(_backX, middle + _corner.y)
        ..arcToPoint(Offset(_backX + _corner.x, middle), radius: _corner)
        ..lineTo(tip, middle)
        ..moveTo(tip - 5, middle - 5)
        ..lineTo(tip, middle)
        ..lineTo(tip - 5, middle + 5);
    } else if (last) {
      backPath
        ..moveTo(nodeX, middle)
        ..lineTo(_backX + _corner.x, middle)
        ..arcToPoint(Offset(_backX, middle - _corner.y), radius: _corner)
        ..lineTo(_backX, 0);
    } else {
      backPath
        ..moveTo(_backX, 0)
        ..lineTo(_backX, size.height);
    }
    canvas.drawPath(backPath, line..color = back);

    final forwardPath = Path();
    if (!first) {
      final tip = middle - nodeSize / 2 - 3;
      forwardPath
        ..moveTo(nodeX, 0)
        ..lineTo(nodeX, tip)
        ..moveTo(nodeX - 5, tip - 5)
        ..lineTo(nodeX, tip)
        ..lineTo(nodeX + 5, tip - 5);
    }
    if (!last) {
      forwardPath
        ..moveTo(nodeX, middle)
        ..lineTo(nodeX, size.height);
    }
    canvas.drawPath(forwardPath, line..color = forward);
  }

  @override
  bool shouldRepaint(_LoopPainter old) =>
      first != old.first ||
      last != old.last ||
      forward != old.forward ||
      back != old.back;
}
