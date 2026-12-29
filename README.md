# Trade · MIU Mobile Programming

The shared Trade project already has all four migrations. Do not rerun them there, and do not use supabase db push, because its recorded version numbers differ from the filenames. The app uses app_listings, proposals and app_proposal_participants. Earlier listings and proposals remain in separate legacy tables and will not appear in this client. Use the fresh installation instructions below only for a separate test database.

This source package builds on GITODE/mobile-devolpment-project commit 8df8916. It includes the Android wrapper from the local Flutter SDK. Keep the generated project files as supplied.

## Test database

Use a new Supabase test project with email authentication enabled. In SQL Editor run the files in supabase/migrations in name order: 20261216000000_listings.sql, 20261217200000_proposals.sql, 20261229210000_listing_details.sql, then 20261229230000_listing_specs.sql. The first two are fresh-install migrations. The later two only add to them and keep existing listings and proposals. If tables already exist, stop and compare them first. Never install the old stand-in schema or reset a shared database.

## Windows and Android

Use Flutter 3.47.4, Android SDK and Node 22. Open PowerShell in the extracted trade directory. Copy client.example.json to client.json. Fill in the hosted project's URL and publishable key only. Never place a service-role key in Flutter. The debug APK embeds its build settings.

    flutter doctor
    .\tool\verify.ps1 -CheckOnly
    flutter devices
    .\tool\verify.ps1 -DeviceId emulator-5554

Replace emulator-5554 with the actual emulator ID. Omit -DeviceId to build without installing. The script runs server and Flutter checks, stops on failure, and writes build/verification/checks.txt. The APK path is build/app/outputs/flutter-apk/app-debug.apk. To launch interactively after setup:

    flutter run --dart-define-from-file=client.json

## Listing photos

Photos are stored in the Cloudflare R2 bucket trade-listing-photos. The app never holds R2 keys. It uploads through the Worker in worker/, which checks the Supabase sign-in, accepts JPEG, PNG or WebP up to 5 MB and returns a key. Listings store those keys. Anyone with a photo's link can view it. The app uses the deployed Worker by default. Add --dart-define=PHOTOS_URL=... to use another one. Redeploy after a change with this command.

    npx wrangler deploy --config worker/wrangler.jsonc

## Proposal transport

The default client.example.json uses the Supabase Flutter SDK directly. The authenticated client calls create_proposal and respond_to_proposal. To use Ahmed's proxy instead, set SERVER_URL in client.json and start the server in a separate terminal. Copy server/.env.example to server/.env and configure the same project URL and publishable key. Use http://10.0.2.2:3000 for a debug Android emulator or HTTPS for a real phone.

    npm --prefix server start

The proxy is also deployed as a Cloudflare Worker at https://trade-server.ahmed2303479.workers.dev. Use that address as SERVER_URL on a real phone. Redeploy after a change with this command.

    npx wrangler deploy --config server/wrangler.jsonc

The proxy runs on Node 22 without additional packages. Use npm --prefix server ci for the multi-account database tests. These tests create accounts and require a separate local Supabase environment with the migrations applied, Docker running and local credentials in server/.env. Never point the account tests at a shared project.

    npm --prefix server test
    npm --prefix server run test:e2e

## Verification

See docs/verification.md for the demo, interface contracts and lab references. The December 24 Android debug build passed static analysis, 25 Flutter tests and 11 Node tests. It opened on the Pixel 7 emulator and initialized Supabase. The sign-in form was visible. Live sign-in, persistence, account switching and multi-user rehearsals still need confirmed test accounts.

Run the isolated database suite from the project root with Node 22.

    npm ci --prefix tool/db --ignore-scripts
    node --test tool/db/trades.test.mjs

The suite runs all migrations on an in-memory PostgreSQL engine. It simulates four user identities and checks permissions and trade decisions. It does not contact a hosted database or validate real email delivery. The separate server/e2e suite needs local Supabase.

The optional Build-Trade.cmd launcher is specific to the original Windows machine. On another computer, use the Flutter commands above. Use the installed Android SDK and a writable Flutter SDK. Set SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY in client.json. Leave SERVER_URL empty for direct database calls.
