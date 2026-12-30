# Trade offer notifications

When someone sends a swap offer that includes your item, your phone gets a notification.
Flow: offer saved in Supabase -> database webhook -> `notify-proposal` function -> Firebase -> phone.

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

## 4. Function secrets (Supabase dashboard > Edge Functions > Secrets)
- `FIREBASE_SERVICE_ACCOUNT`: the whole JSON from Firebase > Project settings > Service accounts > Generate new private key.
- `WEBHOOK_SECRET`: the value of `notify_proposal_webhook_secret` in Supabase > Integrations > Vault (created in step 6).

Never commit or share the private key file.

## 5. Deploy the function
    npx supabase@3 login
    npx supabase@3 link --project-ref YOUR_PROJECT_REF
    npx supabase@3 functions deploy notify-proposal --no-verify-jwt

## 6. Webhook
In the SQL Editor run `supabase/webhook.sql` once. It creates the secret and a trigger that calls
`notify-proposal` for each new pending row in `app_proposal_participants`.

## 7. Chat messages
Run `supabase/migrations/20261231000000_community.sql`, then deploy the function again (step 5).
If `supabase/webhook.sql` has already run in this project, run only its statement
`create trigger notify_message`. Running the whole file again fails, because the secret exists.

## 8. Requests for cash
Run `supabase/migrations/20261231120000_trade_cash.sql`, then deploy the function again (step 5).
If `supabase/webhook.sql` has already run in this project, run only its last statement,
`create trigger notify_cash_request`.

## 9. Try it
Needs an Android phone, or an emulator with Google Play. Sign in as user B on it and allow
notifications, then close the app. As user A on another device, send an offer that includes B's item.

## Tests
    node --test supabase/functions/notify-proposal/handler.test.mjs
    cd tool/db && npm ci && node --test device_tokens.test.mjs trades.test.mjs
