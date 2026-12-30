# Trade · MIU Mobile Programming

The app talks only to the Node server in server/. The server keeps its data in Supabase: the database, the accounts and the photos.

The shared Trade project already has the migrations up to 20261231120000_trade_cash.sql. 20261231200000_photo_storage.sql and 20261231230000_trader_profiles.sql are newer: run each there once if it has not been run. Do not rerun them there, and do not use supabase db push, because its recorded version numbers differ from the filenames. The app uses app_listings, proposals and app_proposal_participants. Earlier listings and proposals remain in separate legacy tables and will not appear in this client. Use the fresh installation instructions below only for a separate test database.

This source package builds on GITODE/mobile-devolpment-project commit 8df8916. It includes the Android wrapper from the local Flutter SDK. Keep the generated project files as supplied.

## Test database

Use a new Supabase test project with email authentication enabled. In SQL Editor run the files in supabase/migrations in name order: 20261216000000_listings.sql, 20261217200000_proposals.sql, 20261229210000_listing_details.sql, 20261229230000_listing_specs.sql, 20261230000000_open_offers.sql, 20261230120000_listing_destination.sql, 20261230180000_guest_browsing.sql, 20261231000000_community.sql, 20261231120000_trade_cash.sql, 20261231200000_photo_storage.sql, then 20261231230000_trader_profiles.sql. The first two are fresh-install migrations. The later ones only add to them and keep existing listings and proposals. If tables already exist, stop and compare them first. Never install the old stand-in schema or reset a shared database.

## Windows and Android

Use Flutter 3.47.4, Android SDK and Node 22. Open PowerShell in the extracted trade directory. Copy client.example.json to client.json and set SERVER_URL to the Node server: http://10.0.2.2:3000 for a server on this computer and the Android emulator, or an HTTPS address for a real phone. No Supabase key goes in Flutter. The debug APK embeds its build settings.

    flutter doctor
    .\tool\verify.ps1 -CheckOnly
    flutter devices
    .\tool\verify.ps1 -DeviceId emulator-5554

Replace emulator-5554 with the actual emulator ID. Omit -DeviceId to build without installing. The script runs server and Flutter checks, stops on failure, and writes build/verification/checks.txt. The APK path is build/app/outputs/flutter-apk/app-debug.apk. To launch interactively after setup:

    flutter run --dart-define-from-file=client.json

## Node server

Copy server/.env.example to server/.env and enter the Supabase URL and publishable key. Then start the server and leave the terminal open.

    npm --prefix server start

It needs Node 22 and no packages. server/app.mjs lists every route. Each request goes to Supabase as the signed-in user, so Row Level Security still decides what they can see and change. The secret key is only for notifications and tool/copy-photos.mjs.

To host it, run the same command with the same settings on any Node host. It is also set up for Cloudflare.

    npx wrangler deploy --config server/wrangler.jsonc

Supabase limits sign-ins and refreshes for each IP address, and all users now share the server's. That is enough for a class demo. Raise the limits under Authentication > Rate Limits for more users.

## iPhone

GitHub Actions builds the iPhone app on a Mac (.github/workflows/ios-ipa.yml). It builds what is pushed, not uncommitted changes. Save client.json as a repository secret once, and again whenever it changes. SERVER_URL must be an HTTPS address.

    Get-Content client.json -Raw | gh secret set CLIENT_JSON --repo GITODE/mobile-devolpment-project

Push to the ios-ipa branch to start a build. Once the workflow is on main, you can also use Actions > iOS IPA > Run workflow. Download Trade-ipa from the finished run and unzip it to get Trade.ipa. It is unsigned, so tapping it on a phone does not install it. Connect an iPhone with iOS 15 or later and let xtool sign and install it.

    xtool install Trade.ipa

With a free Apple ID the app stops opening after 7 days. Install it again to renew it. Notifications do not work on iPhone, because Firebase is set up for Android only.

## Listing photos

The app uploads photos to the Node server, which checks that they are JPEG, PNG or WebP up to 5 MB and stores them in the listing-photos bucket in Supabase Storage. This needs supabase/migrations/20261231200000_photo_storage.sql. Listings store the photo's key. Anyone with a photo's link can view it.

Older photos were kept on Cloudflare. After the migration, set SUPABASE_SECRET_KEY in server/.env and copy them once.

    node --env-file=server/.env tool/copy-photos.mjs

## Demo listings

tool/demo fills the marketplace for a presentation. The listings go through the server client.json names, where everyone using it can see them. Set the SERVER_URL environment variable to use another one, such as http://localhost:3000.

1. Optional: add more photos to tool/demo/photos, named after the item, such as clean-code.jpg. The ones there are free to use with credit: see CREDITS.md. A name added to credits.json is shown in the listing's description. Items without one show their category icon. Use only photos you may publish. Add them before the first run, because a listing that is already published is skipped.
2. Run this command. It creates an account for everyone in people.json, then publishes the items from their area. Running it again adds only what is missing.

    node tool/demo/seed.mjs

The emails and random passwords are saved in tool/demo/accounts.json, which Git ignores. Keep that file: without it the script cannot use the accounts again. The phone numbers are fictional and are not on WhatsApp. To show the WhatsApp step, put your own number in an account with Edit profile. Numbers appear only after a trade is agreed.

To check the logins and give them an easier password, add it to this command. List emails after it to change only those.

    node tool/demo/set-password.mjs <new password>

To prepare trades for a live demo, run this after seed.mjs. It leaves ahmed.mostafa@test.com one tap from finishing three trades: a three-person trade to accept, a three-person trade to mark as done, and a two-person trade with a conversation. Run it again after a rehearsal to get fresh ones. If a password was changed in the app, it asks for the new one once.

    node tool/demo/trades.mjs

To remove a demo listing, sign in with its account and withdraw it under Mine.

## Favorites, reports, blocking and chat

These need supabase/migrations/20261231000000_community.sql. Each proposal has one chat for its traders. docs/notifications.md covers the push for new messages.

Reports appear under Account for admins only. To make someone an admin, create their account in the app or with node tool/demo/create-admin.mjs, then run this in the SQL Editor. The app cannot do it, so nobody can promote themselves.

    insert into public.app_admins select id from auth.users where email = 'admin@example.com';

## Extra cash

This needs supabase/migrations/20261231120000_trade_cash.sql. In a two-person trade, the trader making the offer can add cash in EGP. The listing owner can instead ask once for a higher total, which the first trader then accepts or declines. The app only records the amount. The traders pay each other when they swap.

## Server tests

The server tests need no packages or network. The multi-account tests need npm --prefix server ci, and a separate local Supabase environment with the migrations applied, Docker running and local credentials in server/.env.e2e. They create accounts, so never point them at a shared project.

    npm --prefix server test
    npm --prefix server run test:e2e

## Verification

See docs/verification.md for the demo, interface contracts and lab references. The December 24 Android debug build passed static analysis, 25 Flutter tests and 11 Node tests. It opened on the Pixel 7 emulator and initialized Supabase. The sign-in form was visible. Live sign-in, persistence, account switching and multi-user rehearsals still need confirmed test accounts.

Run the isolated database suite from the project root with Node 22.

    npm ci --prefix tool/db --ignore-scripts
    node --test tool/db/trades.test.mjs

The suite runs all migrations on an in-memory PostgreSQL engine. It simulates four user identities and checks permissions and trade decisions. It does not contact a hosted database or validate real email delivery. The separate server/e2e suite needs local Supabase.

The optional Build-Trade.cmd launcher is specific to the original Windows machine. On another computer, use the Flutter commands above. Use the installed Android SDK and a writable Flutter SDK. Set SERVER_URL in client.json.
