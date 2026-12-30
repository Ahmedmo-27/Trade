import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'account.dart' show Avatar;
import 'brand_widgets.dart';
import 'community.dart';
import 'item_details.dart';
import 'listing.dart';
import 'listing_detail_screen.dart';

String _reportedBy(int reports) =>
    'Reported by $reports ${reports == 1 ? 'trader' : 'traders'}';

/// A trader's photo, or an icon while it loads or when there is none.
class TraderAvatar extends ConsumerWidget {
  const TraderAvatar(this.community, this.userId,
      {super.key, this.radius = 20});

  final Community community;
  final String userId;
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final photo = ref.watch(traderProvider((community, userId))).value?.photo;
    return Avatar(photo == null ? '' : photoUrl(photo), radius: radius);
  }
}

/// Opens the trader's profile.
class TraderTile extends ConsumerWidget {
  const TraderTile({
    super.key,
    required this.community,
    required this.userId,
    required this.fallback,
    this.onOpen,
  });

  final Community community;
  final String userId;

  /// Shown until the name is known.
  final String fallback;

  /// See [TraderScreen.onOpen].
  final void Function(Listing)? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trader = ref.watch(traderProvider((community, userId))).value;
    final reports = trader?.reports ?? 0;
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: TraderAvatar(community, userId),
        title: Text(trader?.name ?? fallback),
        subtitle: Text(reports > 0 ? _reportedBy(reports) : 'View profile'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => TraderScreen(
            community: community,
            userId: userId,
            fallback: fallback,
            onOpen: onOpen,
          ),
        )),
      ),
    );
  }
}

/// Another trader's name, photo, reports and active listings.
class TraderScreen extends ConsumerWidget {
  const TraderScreen({
    super.key,
    required this.community,
    required this.userId,
    required this.fallback,
    this.onOpen,
  });

  final Community community;
  final String userId;
  final String fallback;

  /// Opens a listing where the user can make an offer. Null only shows it.
  final void Function(Listing)? onOpen;

  void _view(BuildContext context, Listing row) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ListingDetailScreen(
          item: row.have,
          details: row.details,
          wants: row.wantSummary,
        ),
      ));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (community, userId);
    final profile = ref.watch(traderProvider(key));
    final listings = ref.watch(traderListingsProvider(key));
    final text = Theme.of(context).textTheme;
    final trader = profile.value;
    final rows = listings.value;
    final failed = profile.hasError || listings.hasError;
    return Scaffold(
      appBar: AppBar(title: const Text('Trader profile')),
      body: failed && !profile.isLoading && !listings.isLoading
          ? EmptyState(
              icon: Icons.cloud_off_outlined,
              title: 'Could not load this profile',
              message: 'Check your connection and try again.',
              action: FilledButton(
                onPressed: () {
                  ref.invalidate(traderProvider(key));
                  ref.invalidate(traderListingsProvider(key));
                },
                child: const Text('Try again'),
              ),
            )
          : trader == null || rows == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Center(child: TraderAvatar(community, userId, radius: 52)),
                    const SizedBox(height: 12),
                    Text(trader.name ?? fallback,
                        style: text.headlineSmall, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    Card(
                      margin: EdgeInsets.zero,
                      child: ListTile(
                        leading: Icon(trader.reports > 0
                            ? Icons.flag_outlined
                            : Icons.verified_user_outlined),
                        title: Text(trader.reports > 0
                            ? _reportedBy(trader.reports)
                            : 'No reports'),
                        subtitle: trader.reports > 0
                            ? const Text('A report is one trader\'s claim. '
                                'It may not have been checked or confirmed.')
                            : null,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text('Listings', style: text.titleLarge),
                    const SizedBox(height: 8),
                    if (rows.isEmpty) const Text('No active listings.'),
                    for (final row in rows)
                      Card(
                        child: ListTile(
                          onTap: () => onOpen == null
                              ? _view(context, row)
                              : onOpen!(row),
                          leading: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: SizedBox.square(
                              dimension: 56,
                              child: ItemPhoto(
                                photo: row.details.photos.firstOrNull,
                                category: row.details.category,
                                cacheWidth: 200,
                              ),
                            ),
                          ),
                          title: Text(row.have),
                          subtitle: Text('Wants: ${row.wantSummary}'),
                        ),
                      ),
                  ],
                ),
    );
  }
}
