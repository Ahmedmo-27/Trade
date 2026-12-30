import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'brand_widgets.dart';
import 'browse.dart' show listedAgo;
import 'community.dart';
import 'notifications.dart';
import 'proposals/proposal_repository.dart';
import 'proposals/proposal_widgets.dart';
import 'trader.dart';

/// The conversation about one proposal.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({
    super.key,
    required this.community,
    required this.proposalId,
    required this.nameOf,
    this.showProfiles = true,
    this.readOnly,
    this.actions = const [],
  });

  final Community community;
  final String proposalId;

  /// The name above another trader's message until their real one is known.
  final String Function(String userId) nameOf;

  /// Off for an admin, who sees each trader's part in the report instead.
  final bool showProfiles;

  /// Why nobody can write here. Null shows the text field.
  final String? readOnly;
  final List<Widget> actions;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _text = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    openChat = widget.proposalId;
  }

  @override
  void dispose() {
    openChat = null;
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (_sending || body.isEmpty) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.community.send(widget.proposalId, body);
      if (mounted) _text.clear();
    } catch (error) {
      _error = error is ProposalException
          ? error.message
          : 'Not sent. Check your connection and try again.';
    }
    if (mounted) setState(() => _sending = false);
  }

  Widget _bubble(ChatMessage message) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final sender = message.senderId;
    final mine = sender == widget.community.userId;
    final showProfile = !mine && widget.showProfiles;
    final fallback = mine ? 'You' : widget.nameOf(sender);
    final name = showProfile
        ? ref.watch(traderProvider((widget.community, sender))).value?.name ??
            fallback
        : fallback;
    final bubble = Align(
      alignment: mine
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Container(
        constraints:
            BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.8),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color:
              mine ? colors.primaryContainer : colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$name · ${listedAgo(message.sentAt, DateTime.now())}',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
            Text(message.body, style: theme.textTheme.bodyLarge),
          ],
        ),
      ),
    );
    if (!showProfile) return bubble;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IconButton(
          tooltip: 'View $name\'s profile',
          padding: EdgeInsets.zero,
          icon: TraderAvatar(widget.community, sender),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => TraderScreen(
              community: widget.community,
              userId: sender,
              fallback: fallback,
            ),
          )),
        ),
        Expanded(child: bubble),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = messagesProvider((widget.community, widget.proposalId));
    final chat = ref.watch(provider);
    // Still the last messages after the connection drops.
    final messages = chat.value;
    return Scaffold(
      appBar: AppBar(title: const Text('Chat'), actions: widget.actions),
      body: SafeArea(
        child: Column(
          children: [
            if (chat.hasError)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Column(
                  children: [
                    const ErrorNotice('New messages are not arriving.'),
                    TextButton(
                      onPressed: () => ref.invalidate(provider),
                      child: const Text('Reconnect'),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: messages == null
                  ? chat.hasError
                      ? const SizedBox()
                      : const Center(child: CircularProgressIndicator())
                  : messages.isEmpty
                      ? const EmptyState(
                          icon: Icons.chat_bubble_outline,
                          title: 'No messages yet',
                          message: 'Everyone in this trade can read the chat.',
                        )
                      : ListView.builder(
                          reverse: true,
                          padding: const EdgeInsets.all(16),
                          itemCount: messages.length,
                          itemBuilder: (_, index) => _bubble(messages[index]),
                        ),
            ),
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: ErrorNotice(error),
              ),
            if (widget.readOnly case final reason?)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(reason, textAlign: TextAlign.center),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _text,
                        readOnly: _sending,
                        minLines: 1,
                        maxLines: 4,
                        // The database's limit.
                        maxLength: 1000,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                            hintText: 'Write a message', counterText: ''),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Send',
                      icon: const Icon(Icons.send),
                      onPressed: _sending ? null : _send,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
