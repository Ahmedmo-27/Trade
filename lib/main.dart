import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'brand_widgets.dart';
import 'proposals/proposals_screen.dart';
import 'proposals/supabase_proposal_repository.dart';
import 'theme.dart';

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
          return const EmptyState(
            icon: Icons.lock_outline,
            title: 'You are signed out',
            message: 'Sign in to see your proposals.',
          );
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

class TradeApp extends StatefulWidget {
  const TradeApp({super.key, required this.proposals});

  final Widget proposals;

  @override
  State<TradeApp> createState() => _TradeAppState();
}

class _TradeAppState extends State<TradeApp> {
  // shortcut: a manual choice lasts until the app closes, store it if users
  // ask for it to be remembered.
  ThemeMode _themeMode = ThemeMode.system;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Trade',
      debugShowCheckedModeBanner: false,
      theme: tradeTheme(Brightness.light),
      darkTheme: tradeTheme(Brightness.dark),
      themeMode: _themeMode,
      home: TradeHome(
        proposals: widget.proposals,
        onThemeChanged: (mode) => setState(() => _themeMode = mode),
      ),
    );
  }
}

class TradeHome extends StatefulWidget {
  const TradeHome({
    super.key,
    required this.proposals,
    required this.onThemeChanged,
  });

  final Widget proposals;
  final ValueChanged<ThemeMode> onThemeChanged;

  @override
  State<TradeHome> createState() => _TradeHomeState();
}

class _TradeHomeState extends State<TradeHome> {
  int _selectedIndex = 0;

  static const _icons = [Icons.inventory_2_outlined, Icons.swap_horiz];
  static const _titles = ['Listings', 'Matches'];
  static const _messages = [
    'Listing and wish list features are pending.',
    'Trade matching is pending.',
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            DecoratedBox(
              // The logo's dark green needs a light tile in dark mode.
              decoration: BoxDecoration(
                color: isDark ? Colors.white : null,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Image.asset(
                'assets/logo.png',
                height: 32,
                excludeFromSemantics: true,
              ),
            ),
            const SizedBox(width: 8),
            const Text('Trade'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: isDark ? 'Switch to light mode' : 'Switch to dark mode',
            icon: Icon(
              isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            ),
            onPressed: () => widget
                .onThemeChanged(isDark ? ThemeMode.light : ThemeMode.dark),
          ),
        ],
      ),
      body: _selectedIndex == 2
          ? widget.proposals
          : EmptyState(
              icon: _icons[_selectedIndex],
              title: _titles[_selectedIndex],
              message: _messages[_selectedIndex],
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
            selectedIcon: Icon(Icons.inventory_2),
            label: 'Listings',
          ),
          NavigationDestination(
            icon: Icon(Icons.swap_horiz),
            label: 'Matches',
          ),
          NavigationDestination(
            icon: Icon(Icons.handshake_outlined),
            selectedIcon: Icon(Icons.handshake),
            label: 'Proposals',
          ),
        ],
      ),
    );
  }
}
