import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'item_details.dart';
import 'listing.dart';

/// Unfinished listings, kept on this phone. Each account has its own list.
final draftsProvider =
    AsyncNotifierProvider.family<DraftsNotifier, List<Listing>, String>(
  DraftsNotifier.new,
);

// shortcut: every change rewrites the whole list, move to SQLite if a trader
// could keep hundreds of drafts.
class DraftsNotifier extends AsyncNotifier<List<Listing>> {
  DraftsNotifier(this.userId);

  final String userId;

  String get _key => 'listing_drafts_$userId';

  @override
  Future<List<Listing>> build() async =>
      _read(await SharedPreferences.getInstance());

  /// Updates the draft with the same ID, or adds a new one.
  Future<void> save(Listing draft) => _change((drafts) {
        final index = drafts.indexWhere((row) => row.id == draft.id);
        if (index == -1) {
          drafts.add(draft);
        } else {
          drafts[index] = draft;
        }
      });

  Future<void> delete(String id) =>
      _change((drafts) => drafts.removeWhere((row) => row.id == id));

  Future<void> _change(void Function(List<Listing> drafts) change) async {
    final prefs = await SharedPreferences.getInstance();
    // No await between reading and writing, so two quick changes both count.
    final drafts = _read(prefs);
    change(drafts);
    if (!await prefs.setString(_key, jsonEncode(drafts))) {
      throw StateError('Drafts were not saved');
    }
    if (ref.mounted) state = AsyncData(_read(prefs));
  }

  List<Listing> _read(SharedPreferences prefs) => [
        for (final row in jsonDecode(prefs.getString(_key) ?? '[]') as List)
          _draftFromJson(row as Map<String, dynamic>),
      ];
}

/// Unlike [Listing.fromJson], accepts fields that are still empty.
Listing _draftFromJson(Map<String, dynamic> row) => Listing(
      row['id'] as String,
      row['owner_id'] as String,
      row['have'] as String,
      row['want'] as String,
      row['version'] as int,
      row['status'] as String,
      details: ItemDetails.fromJson(row),
      wantCategory: row['want_category'] as String?,
      wantItem: row['want_item'] as String?,
      minCondition: ItemCondition.parse(row['want_min_condition']),
    );

/// The saved drafts, or nothing when there are none.
class DraftSection extends ConsumerWidget {
  const DraftSection({
    super.key,
    required this.userId,
    required this.onOpen,
    required this.onDelete,
  });

  final String userId;
  final ValueChanged<Listing> onOpen;
  final ValueChanged<Listing> onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final drafts = ref.watch(draftsProvider(userId));
    if (drafts.hasError) return const Text('Could not read your drafts.');
    final rows = drafts.value ?? const <Listing>[];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Text('Drafts on this phone',
            style: Theme.of(context).textTheme.titleMedium),
        for (final row in rows)
          Card(
            child: ListTile(
              onTap: () => onOpen(row),
              leading: Icon(categoryIcon(row.details.category)),
              title: Text(row.have.isEmpty ? 'Untitled draft' : row.have),
              subtitle: const Text('Tap to continue'),
              trailing: IconButton(
                tooltip: 'Delete draft',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => onDelete(row),
              ),
            ),
          ),
        const SizedBox(height: 8),
      ],
    );
  }
}
