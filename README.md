# Trade
Flutter starter for the MIU Mobile Development course. Course deadline is December 25, 2026.

## First setup
From the extracted `trade` directory on a machine with Flutter and Android Studio:

```powershell
flutter doctor
flutter create --platforms=android --project-name trade .
flutter pub get
flutter analyze
flutter test
flutter devices
flutter run --dart-define-from-file=server/.env
```

The last command needs `server/.env`, described in the next section.

Run the platform-generation step once, then commit the generated Android project. Teammates who clone the resulting repo start at `flutter pub get`. The Flutter tool may create default project files. Review `git diff` and keep this starter's `lib/main.dart`, `test/widget_test.dart`, and README.

## Server and Supabase
The app and the Node.js server (22 or newer) read the same settings. Create them once, then fill in the Supabase URL and publishable key:

```powershell
Copy-Item server/.env.example server/.env
```

Install, test and start the server:

```powershell
npm --prefix server install
npm --prefix server test
npm --prefix server start
```

The proposal requests return errors until the migrations are applied to your Supabase project.

Database changes go in `supabase/migrations/`. With Docker running, these start a local database and apply every migration to it. The second command erases the local data:

```powershell
npx supabase@3 start
npx supabase@3 db reset
```

Until KAN-36 adds the `listings` table, the proposals migration fails on its own. For local work, copy the stand-in table first. Do not commit the copy:

```powershell
Copy-Item server/e2e/listings_standin.sql supabase/migrations/20261201000000_listings.sql
```

To run the app on the Android emulator against the local database, override the address, because `127.0.0.1` there means the emulator itself:

```powershell
flutter run --dart-define-from-file=server/.env --dart-define=SUPABASE_URL=http://10.0.2.2:54321
```

The multi-account and race tests (KAN-48) create accounts, so they only run against the local database. Put the API URL and publishable key from `npx supabase@3 status` in `server/.env`, then run:

```powershell
npm --prefix server run test:e2e
```

## Team workflow
1. Open your Jira issue and move it to In Progress.
2. Create a branch from updated main, for example `feature/KAN-13-listings`.
3. Make and test the change. Include the issue ID in the commit and PR title.
4. Open a PR into main and add its link to Jira. After review, merge, verify, and mark Done.

Project setup is KAN-5. The starter has navigation placeholders. Supabase, sign-in, listing data, matching and proposals are implementation work in Jira. Keep database service-role credentials out of Flutter and Git.

## Publish the first commit
Create an empty private GitHub repository named `trade` under your team account. Run these from the project folder and replace the example URL with the actual repository URL:

```powershell
git init -b main
git add .
git commit -m "KAN-5 Start Trade Flutter app"
git remote add origin https://github.com/YOUR-TEAM/trade.git
git push -u origin main
```

Then add the three developers as collaborators. If `flutter create` initialized Git, use `git branch -M main` instead of the first command.
