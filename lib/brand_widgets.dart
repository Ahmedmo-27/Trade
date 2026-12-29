import 'package:flutter/material.dart';

/// An icon in the logo's rounded hexagon.
class HexIcon extends StatelessWidget {
  const HexIcon(
    this.icon, {
    super.key,
    required this.size,
    required this.background,
    required this.foreground,
  });

  final IconData icon;
  final double size;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: ShapeDecoration(
          color: background,
          shape: const StarBorder.polygon(sides: 6, pointRounding: 0.35),
        ),
        child: Icon(icon, size: size / 2, color: foreground),
      );
}

/// Fills a tab that has nothing to show.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          children: [
            TweenAnimationBuilder(
              // Tabs reuse this widget, so a new title replays the bounce.
              key: ValueKey(title),
              tween: Tween(begin: 0.85, end: 1.0),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 500),
              curve: Curves.elasticOut,
              builder: (_, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: HexIcon(
                icon,
                size: 112,
                background: colors.primaryContainer,
                foreground: colors.primary,
              ),
            ),
            const SizedBox(height: 24),
            Text(title,
                style: theme.textTheme.headlineSmall,
                textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              message,
              style: theme.textTheme.bodyLarge
                  ?.copyWith(color: colors.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
            if (action case final action?) ...[
              const SizedBox(height: 24),
              action,
            ],
          ],
        ),
      ),
    );
  }
}
