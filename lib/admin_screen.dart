import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'brand_widgets.dart';
import 'chat_screen.dart';
import 'community.dart';
import 'listing_detail_screen.dart';
import 'proposals/proposal_repository.dart';

/// The open reports. The database refuses everyone who is not an admin.
class AdminScreen extends ConsumerStatefulWidget {
  const AdminScreen(this.community, {super.key});

  final Community community;

  @override
  ConsumerState<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends ConsumerState<AdminScreen> {
  bool _busy = false;

  Future<void> _refresh() async {
    try {
      ref.invalidate(reportsProvider(widget.community));
      await ref.read(reportsProvider(widget.community).future);
    } catch (_) {
      // build shows a retry button.
    }
  }

  Future<void> _review(Report report, {bool removeListing = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    var message = removeListing ? 'Listing removed' : 'Report reviewed';
    try {
      await widget.community.review(report.id, removeListing: removeListing);
    } catch (error) {
      message = proposalErrorMessage(error);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    await _refresh();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _confirmRemove(Report report) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this listing?'),
        content: Text('${report.item} will be withdrawn and its pending '
            'proposals will close. You cannot undo this.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _review(report, removeListing: true);
    }
  }

  void _open(Widget screen) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => screen));

  Widget _card(Report report) {
    final text = Theme.of(context).textTheme;
    final listing = report.listing;
    final proposalId = report.proposalId;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text(report.reason, style: text.titleMedium),
            Text(proposalId == null
                ? 'Listing: ${report.item}'
                : 'Chat with the owner of ${report.item}'),
            if (report.details.isNotEmpty) Text(report.details),
            if (proposalId == null && listing == null)
              const Text('This listing is no longer active.'),
            Wrap(
              spacing: 8,
              children: [
                if (listing != null)
                  TextButton(
                    onPressed: () => _open(ListingDetailScreen(
                      item: listing.have,
                      details: listing.details,
                      wants: listing.wantSummary,
                    )),
                    child: const Text('View listing'),
                  ),
                if (proposalId != null)
                  TextButton(
                    onPressed: () => _open(ChatScreen(
                      community: widget.community,
                      proposalId: proposalId,
                      nameOf: (id) => id == report.reportedId
                          ? 'Reported trader'
                          : id == report.reporterId
                              ? 'Reporter'
                              : 'Other trader',
                      showProfiles: false,
                      readOnly: 'You are reading this as an admin.',
                    )),
                    child: const Text('Read chat'),
                  ),
                if (listing != null)
                  TextButton(
                    onPressed: _busy ? null : () => _confirmRemove(report),
                    child: const Text('Remove listing'),
                  ),
                FilledButton(
                  onPressed: _busy ? null : () => _review(report),
                  child: const Text('Mark reviewed'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(reportsProvider(widget.community));
    final reports = data.value;
    return Scaffold(
      appBar: AppBar(title: const Text('Reports')),
      body: data.hasError && !data.isLoading
          ? EmptyState(
              icon: Icons.cloud_off_outlined,
              title: 'Could not load reports',
              message: 'Check your connection and try again.',
              action: FilledButton(
                  onPressed: _refresh, child: const Text('Try again')),
            )
          : reports == null
              ? const Center(child: CircularProgressIndicator())
              : reports.isEmpty
                  ? const EmptyState(
                      icon: Icons.verified_user_outlined,
                      title: 'No open reports',
                      message: 'New reports appear here.',
                    )
                  : RefreshIndicator(
                      onRefresh: _refresh,
                      child: ListView(
                        padding: const EdgeInsets.all(16),
                        children: [for (final row in reports) _card(row)],
                      ),
                    ),
    );
  }
}
