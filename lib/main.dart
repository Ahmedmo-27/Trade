import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'proposals/proposals_screen.dart';
import 'proposals/supabase_proposal_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  const supabasePublishableKey =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  if (supabaseUrl.isEmpty || supabasePublishableKey.isEmpty) {
    throw StateError(
      'Pass SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY when launching Trade.',
    );
  }

  await Supabase.initialize(
    url: supabaseUrl,
    publishableKey: supabasePublishableKey,
  );

  runApp(const TradeApp(proposals: SignedInProposals()));
}

class SignedInProposals extends StatelessWidget {
  const SignedInProposals({super.key});

  @override
  Widget build(BuildContext context) {
    final supabase = Supabase.instance.client;
    return StreamBuilder(
      stream: supabase.auth.onAuthStateChange,
      builder: (context, _) {
        final userId = supabase.auth.currentUser?.id;
        if (userId == null) {
          return const Center(child: Text('Sign in to see your proposals.'));
        }
        return ProposalsScreen(
          // A new account must not keep the last account's list.
          key: ValueKey(userId),
          currentUserId: userId,
          repository: SupabaseProposalRepository(supabase),
        );
      },
    );
  }
}

class TradeApp extends StatelessWidget {
  const TradeApp({super.key, required this.proposals});

  final Widget proposals;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Trade',
      theme: ThemeData(colorSchemeSeed: const Color(0xFF176B5B)),
      home: TradeHome(proposals: proposals),
    );
  }
}

class TradeHome extends StatefulWidget {
  const TradeHome({super.key, required this.proposals});

  final Widget proposals;

  @override
  State<TradeHome> createState() => _TradeHomeState();
}

class _TradeHomeState extends State<TradeHome> {
  int _selectedIndex = 0;

  static const _titles = ['Listings', 'Matches'];
  static const _messages = [
    'Listing and wish list features are pending.',
    'Trade matching is pending.',
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Trade')),
      body: _selectedIndex == 2
          ? widget.proposals
          : Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _titles[_selectedIndex],
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(_messages[_selectedIndex]),
                ],
              ),
            ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) {
          setState(() {
            _selectedIndex = index;
          });
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            label: 'Listings',
          ),
          NavigationDestination(
            icon: Icon(Icons.swap_horiz),
            label: 'Matches',
          ),
          NavigationDestination(
            icon: Icon(Icons.handshake_outlined),
            label: 'Proposals',
          ),
        ],
      ),
    );
  }
}