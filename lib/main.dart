import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'listing_store.dart';
import 'login.dart';
import 'market_screen.dart';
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

  final client = Supabase.instance.client;
  runApp(AccountGate(
    initialUser: client.auth.currentUser,
    users: client.auth.onAuthStateChange.map((event) => event.session?.user),
    signedIn: (user) {
      final store = ListingStore(client, user.id);
      final repository = SupabaseProposalRepository(client);
      return TradeApp(
        email: user.email,
        onLogout: () => client.auth.signOut(scope: SignOutScope.local),
        pages: [
          for (final matching in [false, true])
            MarketScreen(
              key: ValueKey(matching),
              store: store,
              repository: repository,
              showMatches: matching,
            ),
          ProposalsScreen(currentUserId: user.id, repository: repository),
        ],
      );
    },
  ));
}

/// Keep the navigator inside the account boundary. Even a route pushed
/// before a session expires must disappear when the account changes.
class AccountGate extends StatelessWidget {
  const AccountGate({
    super.key,
    required this.initialUser,
    required this.users,
    required this.signedIn,
  });

  final User? initialUser;
  final Stream<User?> users;
  final Widget Function(User) signedIn;

  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
        initialData: initialUser,
        stream: users,
        builder: (_, snapshot) {
          final user = snapshot.data;
          if (user == null || snapshot.hasError) return const TradeApp();
          return KeyedSubtree(
            key: ValueKey(user.id),
            child: signedIn(user),
          );
        },
      );
}

class TradeApp extends StatefulWidget {
  const TradeApp({super.key, this.pages, this.email, this.onLogout});

  final List<Widget>? pages;
  final String? email;
  final Future<void> Function()? onLogout;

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
      home: widget.pages == null ? const Login() : TradeHome(
        pages: widget.pages!,
        email: widget.email,
        onLogout: widget.onLogout,
        onThemeChanged: (mode) => setState(() => _themeMode = mode),
      ),
    );
  }
}

class TradeHome extends StatefulWidget {
  const TradeHome({
    super.key,
    required this.pages,
    required this.email,
    required this.onLogout,
    required this.onThemeChanged,
  });

  final List<Widget> pages;
  final String? email;
  final Future<void> Function()? onLogout;
  final ValueChanged<ThemeMode> onThemeChanged;

  @override
  State<TradeHome> createState() => _TradeHomeState();
}

class _TradeHomeState extends State<TradeHome> {
  int _selectedIndex = 0;

  bool signingOut = false;

  Future<void> signOut() async {
    if (signingOut) return;
    setState(() => signingOut = true);
    try {
      await widget.onLogout?.call();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not sign out. Try again.')),
      );
    } finally {
      if (mounted) setState(() => signingOut = false);
    }
  }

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
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Trade'),
                  if (widget.email != null)
                    Text(
                      widget.email!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: signingOut || widget.onLogout == null ? null : signOut,
          ),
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
      body: widget.pages[_selectedIndex],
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
