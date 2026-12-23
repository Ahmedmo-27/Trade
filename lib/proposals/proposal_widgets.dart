import 'package:flutter/material.dart';

import 'proposal.dart';

/// Amber is reserved for proposals waiting on the signed-in user.
({IconData icon, Color background, Color foreground}) statusStyle(
  ColorScheme colors,
  ProposalStatus status, {
  required bool needsAnswer,
}) =>
    switch (status) {
      ProposalStatus.pending when needsAnswer => (
          icon: Icons.notifications_active_outlined,
          background: colors.tertiaryContainer,
          foreground: colors.onTertiaryContainer,
        ),
      ProposalStatus.pending => (
          icon: Icons.schedule,
          background: colors.surfaceContainerHigh,
          foreground: colors.onSurface,
        ),
      ProposalStatus.agreed => (
          icon: Icons.check_circle_outline,
          background: colors.primaryContainer,
          foreground: colors.onPrimaryContainer,
        ),
      ProposalStatus.declined => (
          icon: Icons.cancel_outlined,
          background: colors.errorContainer,
          foreground: colors.onErrorContainer,
        ),
      ProposalStatus.expired => (
          icon: Icons.timer_off_outlined,
          background: colors.surfaceContainerHigh,
          foreground: colors.onSurfaceVariant,
        ),
    };

class ErrorNotice extends StatelessWidget {
  const ErrorNotice(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(Icons.error_outline, color: colors.onErrorContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(message,
                  style: TextStyle(color: colors.onErrorContainer)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Keeps the actions, and any error about them, in reach below a long trade.
/// In landscape they share a row, because height is scarce.
class ActionBar extends StatelessWidget {
  const ActionBar({super.key, this.error, required this.actions});

  final String? error;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        border: Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              if (error case final error?) ErrorNotice(error),
              if (landscape)
                Row(
                  spacing: 12,
                  children: [
                    for (final action in actions) Expanded(child: action),
                  ],
                )
              else
                ...actions,
            ],
          ),
        ),
      ),
    );
  }
}
