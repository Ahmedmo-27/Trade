import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'account.dart';
import 'brand_widgets.dart';
import 'community.dart';
import 'item_details.dart';
import 'listing_store.dart';
import 'login.dart';
import 'market_screen.dart';
import 'notifications.dart';
import 'proposals/proposal.dart';
import 'proposals/proposals_screen.dart';
import 'proposals/supabase_proposal_repository.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  const supabasePublishableKey =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  if (supabaseUrl.isEmpty || supabasePublishableKey.isEmpty) {
    runApp(const MissingSettingsApp());
    return;
  }

  await Supabase.initialize(
    url: supabaseUrl,
    publishableKey: supabasePublishableKey,
  );

  final client = Supabase.instance.client;
  // Not awaited: the app must not wait for the permission dialog.
  unawaited(startNotifications(client));
  runApp(
    AccountGate(
      initialUser: client.auth.currentUser,
      users: client.auth.onAuthStateChange.map((event) {
        return event.session?.user;
      }),
      guest: buildGuestApp(client),
      signedIn: buildSignedInApp,
    ),
  );
}

/// Shown when the app was built without its Supabase settings.
class MissingSettingsApp extends StatelessWidget {
  const MissingSettingsApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Trade',
        debugShowCheckedModeBanner: false,
        theme: tradeTheme(Brightness.light),
        darkTheme: tradeTheme(Brightness.dark),
        home: const Scaffold(
          body: SafeArea(
            child: EmptyState(
              icon: Icons.settings_outlined,
              title: 'Supabase settings are missing',
              message: 'Stop the app and run it again with '
                  '--dart-define-from-file=client.json',
            ),
          ),
        ),
      );
}

// Guests browse the listings. The other tabs ask them to sign in.
Widget buildGuestApp(SupabaseClient client) => TradeApp(
      account: const SignInPrompt(
        icon: Icons.person_outline,
        title: 'You are browsing as a guest',
        message: 'Sign in to post items and trade with others.',
      ),
      pages: [
        MarketScreen(
          store: ListingStore(client, ''),
          repository: SupabaseProposalRepository(client),
          showMatches: false,
          community: SupabaseCommunity(client, ''),
        ),
        const SignInPrompt(
          icon: Icons.swap_horiz,
          title: 'Find your matches',
          message: 'Sign in and post an item to see who wants to trade for it.',
        ),
        const SignInPrompt(
          icon: Icons.handshake_outlined,
          title: 'Your proposals',
          message: 'Sign in to send and answer trade proposals.',
        ),
      ],
    );

// Listings and Matches share the same data but show different results.
Widget buildSignedInApp(User user) {
  final client = Supabase.instance.client;
  final store = ListingStore(client, user.id);
  final repository = SupabaseProposalRepository(client);
  final community = SupabaseCommunity(client, user.id);

  final area = user.userMetadata?['area']?.toString() ?? '';
  final places = [
    if (user.userMetadata?['places'] case final List<dynamic> saved)
      for (final place in saved) '$place',
  ];

  return TradeApp(
    email: user.email,
    account: AccountScreen(
      email: user.email,
      firstName: user.userMetadata?['first_name']?.toString() ?? '',
      lastName: user.userMetadata?['last_name']?.toString() ?? '',
      area: area,
      places: places,
      mobile:
          user.userMetadata?['contact_mobile']?.toString() ?? user.phone ?? '',
      photo: user.userMetadata?['avatar_url']?.toString() ?? '',
      pendingEmail: user.newEmail ?? '',
      onChangeLogin: changeLogin,
      community: community,
      onUpload: (bytes) async => photoUrl(await store.uploadPhoto(bytes)),
      onSavePlaces: (area, places) async {
        if (client.auth.currentUser?.id != user.id) {
          throw StateError('Session changed');
        }
        await client.auth.updateUser(
            UserAttributes(data: {'area': area, 'places': places}));
      },
      onSave: (profile) async {
        if (client.auth.currentUser?.id != user.id) {
          throw StateError('Session changed');
        }
        // Agreed traders read the contact, so keep it equal to the profile.
        await repository.saveContact(TraderContact(
            name: '${profile.firstName} ${profile.lastName}',
            phone: profile.mobile));
        await client.auth.updateUser(UserAttributes(data: {
          'first_name': profile.firstName,
          'last_name': profile.lastName,
          'contact_mobile': profile.mobile,
          'avatar_url': profile.photo,
        }));
      },
    ),
    onLogout: () async {
      await stopNotifications(client);
      await client.auth.signOut(scope: SignOutScope.local);
    },
    pages: [
      MarketScreen(
        key: const ValueKey('listings'),
        store: store,
        repository: repository,
        community: community,
        area: area,
        places: places,
        showMatches: false,
      ),
      MarketScreen(
        key: const ValueKey('matches'),
        store: store,
        repository: repository,
        community: community,
        area: area,
        places: places,
        showMatches: true,
      ),
      ProposalsScreen(
          currentUserId: user.id,
          repository: repository,
          community: community),
    ],
  );
}

// Listen for login, logout and account changes.
class AccountGate extends StatelessWidget {
  const AccountGate({
    super.key,
    required this.initialUser,
    required this.users,
    required this.guest,
    required this.signedIn,
  });

  final User? initialUser;
  final Stream<User?> users;
  final Widget guest;
  final Widget Function(User) signedIn;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      initialData: initialUser,
      stream: users,
      builder: (context, snapshot) {
        final user = snapshot.data;
        if (user == null || snapshot.hasError) {
          return guest;
        }

        // Clear the previous user's navigation history when accounts change.
        return KeyedSubtree(
          key: ValueKey(user.id),
          child: signedIn(user),
        );
      },
    );
  }
}

// Lab 6: the notifier holds the theme and handles changes.
final themeProvider = NotifierProvider<ThemeNotifier, ThemeMode>(
  ThemeNotifier.new,
);

class ThemeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.system;

  void toggle(bool isDark) {
    if (isDark) {
      state = ThemeMode.light;
    } else {
      state = ThemeMode.dark;
    }
  }
}

class TradeApp extends StatelessWidget {
  const TradeApp(
      {super.key,
      required this.pages,
      this.account,
      this.email,
      this.onLogout});

  final List<Widget> pages;
  final Widget? account;
  final String? email;

  /// Null for a guest, who gets a sign-in button instead.
  final Future<void> Function()? onLogout;

  Widget buildHome() {
    return TradeHome(
        pages: [...pages, account ?? AccountScreen(email: email)],
        email: email,
        onLogout: onLogout);
  }

  @override
  Widget build(BuildContext context) {
    // Give each account its own theme state.
    return ProviderScope(child: ThemedApp(home: buildHome()));
  }
}

class ThemedApp extends ConsumerWidget {
  const ThemedApp({super.key, required this.home});
  final Widget home;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeProvider);
    return MaterialApp(
      title: 'Trade',
      scaffoldMessengerKey: messengerKey,
      debugShowCheckedModeBanner: false,
      theme: tradeTheme(Brightness.light),
      darkTheme: tradeTheme(Brightness.dark),
      themeMode: mode,
      home: home,
    );
  }
}

class ThemeButton extends ConsumerWidget {
  const ThemeButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return IconButton(
      tooltip: isDark ? 'Switch to light mode' : 'Switch to dark mode',
      icon: Icon(isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
      onPressed: () {
        ref.read(themeProvider.notifier).toggle(isDark);
      },
    );
  }
}

class TradeHome extends StatefulWidget {
  const TradeHome({
    super.key,
    required this.pages,
    required this.email,
    required this.onLogout,
  });

  final List<Widget> pages;
  final String? email;
  final Future<void> Function()? onLogout;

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

  void selectTab(int index) {
    setState(() {
      _selectedIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: buildAppBar(),
      body: widget.pages[_selectedIndex],
      bottomNavigationBar: buildNavigationBar(),
    );
  }

  AppBar buildAppBar() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AppBar(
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
        if (widget.onLogout == null)
          IconButton(
            tooltip: 'Sign in',
            icon: const Icon(Icons.login),
            onPressed: () => openLogin(context),
          )
        else
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: signingOut ? null : signOut,
          ),
        const ThemeButton(),
      ],
    );
  }

  NavigationBar buildNavigationBar() {
    return NavigationBar(
      selectedIndex: _selectedIndex,
      onDestinationSelected: selectTab,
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
        NavigationDestination(
          icon: Icon(Icons.person_outline),
          selectedIcon: Icon(Icons.person),
          label: 'Account',
        ),
      ],
    );
  }
}
