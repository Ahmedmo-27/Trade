# Trade offer notifications

When someone sends a swap offer that includes your item, your phone gets a notification.
Flow: offer saved in Supabase -> database webhook -> Node server (`/notifications`) -> Firebase -> phone.

## 1. Add the packages
    flutter pub add firebase_core firebase_messaging

## 2. Connect Firebase (once)
1. Create a project at https://console.firebase.google.com
2. Install the tools:
       npm install -g firebase-tools
       firebase login
       dart pub global activate flutterfire_cli
3. In the project folder run `flutterfire configure` and choose **Android** only.

## 3. Database
In the Supabase SQL Editor run `supabase/migrations/20261229000000_device_tokens.sql` once.

## 4. Server settings
Set these where the Node server runs, or in `server/.env`. With any of them missing, the server starts with
notifications off.
- `SUPABASE_SECRET_KEY`: Supabase > Project settings > API keys. It finds the other traders' phones.
- `FIREBASE_SERVICE_ACCOUNT`: the whole JSON from Firebase > Project settings > Service accounts > Generate new private key.
- `WEBHOOK_SECRET`: the value of `notify_proposal_webhook_secret` in Supabase > Integrations > Vault (created in step 5).

Never commit or share these.

## 5. Webhook
The server must be online first, because Supabase cannot reach a laptop. Put its address in
`supabase/webhook.sql`, then run the file once in the SQL Editor. It creates the secret and the triggers that call
the server for each new offer, chat message and request for cash.

Where the file has already run with an older address, run only its `create or replace function` statement.

## 6. Try it
Needs an Android phone, or an emulator with Google Play. Sign in as user B on it and allow
notifications, then close the app. As user A on another device, send an offer that includes B's item.

## Tests
    node --test server/push.test.mjs
    cd tool/db && npm ci && node --test device_tokens.test.mjs trades.test.mjs
