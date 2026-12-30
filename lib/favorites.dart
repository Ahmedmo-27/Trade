import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'community.dart';
import 'login.dart';

/// The IDs of the saved listings.
final favoritesProvider = AsyncNotifierProvider.autoDispose
    .family<FavoritesNotifier, Set<String>, Community>(
  FavoritesNotifier.new,
  retry: (_, __) => null,
);

class FavoritesNotifier extends AsyncNotifier<Set<String>> {
  FavoritesNotifier(this.community);

  final Community community;

  @override
  Future<Set<String>> build() => community.favorites();

  /// Fills the heart at once, and puts it back if saving fails.
  Future<void> toggle(String id) async {
    final saved = !(state.value ?? const {}).contains(id);
    _set(id, saved);
    try {
      await community.setFavorite(id, saved);
    } catch (_) {
      if (ref.mounted) _set(id, !saved);
      rethrow;
    }
  }

  void _set(String id, bool saved) {
    final ids = {...?state.value};
    saved ? ids.add(id) : ids.remove(id);
    state = AsyncData(ids);
  }
}

class HeartButton extends ConsumerWidget {
  const HeartButton(
      {super.key, required this.community, required this.listingId});

  final Community community;
  final String listingId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = favoritesProvider(community);
    final favorites = ref.watch(provider);
    final saved = favorites.value?.contains(listingId) ?? false;
    return IconButton.filledTonal(
      tooltip: saved ? 'Remove from saved' : 'Save',
      isSelected: saved,
      icon: const Icon(Icons.favorite_border),
      selectedIcon: const Icon(Icons.favorite),
      // Until they load, a tap could remove what it was meant to save.
      onPressed: favorites.isLoading
          ? null
          : () async {
              if (community.userId.isEmpty) {
                return openLogin(context, 'Sign in to save items.');
              }
              final messenger = ScaffoldMessenger.of(context);
              try {
                await ref.read(provider.notifier).toggle(listingId);
              } catch (_) {
                messenger.showSnackBar(const SnackBar(
                    content: Text('Could not save. Check your connection.')));
              }
            },
    );
  }
}
