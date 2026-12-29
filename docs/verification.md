# Trade demonstration and acceptance checks

The shared Trade project already has all four migrations. Do not rerun them there, and do not use supabase db push, because its recorded version numbers differ from the filenames. The app uses app_listings, proposals and app_proposal_participants. Earlier listings and proposals remain in separate legacy tables and will not appear in this client. Use the fresh installation instructions below only for a separate test database.

Source base is GitHub 8df8916 plus the changes in this package. Use a clean Supabase test project. Keep the earlier database and its listings untouched. Run the four migrations in name order.

| Jira | Check | Expected observation |
| --- | --- | --- |
| KAN-36 | Apply listings, then proposals. Read listings with two accounts. | Both can see active listings. Only the owner can withdraw. The other account cannot see withdrawn rows. |
| KAN-37 | Register with a new email. Confirm if requested. Login, close and restart the app. | The same email is shown in Home. Invalid credentials stay on Login. |
| KAN-38 | Open a proposal. End the session and log in as a different user. Press Back. | Old routes and the previous inbox are unavailable. |
| KAN-38 | Publish the four rows in fixtures.json using separate accounts. Start both exchanges as Ahmed. | Ahmed gives PlayStation to Mohamed, Mohamed gives Laptop to Sara, Sara gives Camera to Ahmed. The fourth account only sees the direct proposal. |
| KAN-38 | Have Mohamed accept and Sara decline. Start the three-way proposal again and have both accept. | A decline leaves items available. The final unanimous approval commits exactly three listings. The competing direct offer expires. |
| KAN-38 | Publish a fresh inverse pair and accept. Withdraw a different listing after the preview opens. | The direct pair commits. The stale preview fails without a partial commitment. |
| KAN-39 | Run the Windows build script, install on an emulator, and repeat the demo. | Capture the actual checks log, APK hash, device ID and observed result. |

## Item details and handover (29 December)

A listing now has a category, brand and model, details for that category, what is included, a condition, known faults, a description, an area and one to five photos. The request has a category with an optional brand or model and an optional minimum condition. The database and the app apply the same rule. test/fixtures/match_cases.json is checked against both.

| Check | Expected observation |
| --- | --- |
| Offer a Canon EOS R50 (Like new) for any phone. From another account offer a used phone for any camera, Like new or better. | Both accounts see a direct match. Editing the camera to Used removes it. |
| Confirm or accept a trade for the first time. | The app asks for a name and phone. Cancel sends nothing. |
| Open the trade before and after the last person accepts. | Names and phone numbers appear only once it is Agreed. |
| Tap I received my item from each account. | The trade stays Agreed until the last receipt, then shows Completed. |

Completed is worked out from the receipts. The database status stays agreed, so older builds can still open the inbox. An agreed trade cannot be cancelled in the app.

## Code walkthrough

Lab 7 covers the email forms, Supabase sign-up, password login, and logout. Login pushes a new registration route. A registration without a session returns to the login screen with the email filled in. AccountGate observes the session and replaces the whole navigator on an account change.

Lecture 6 distinguishes short-lived widget state from shared state. The selected tab, validation messages and pending button state belong to their widgets. Supabase owns the shared session. Listings uses an interface so tests can replace the database with an in-memory list.

Lecture 5 covers HTTP and JSON. Listing.fromJson parses rows. The matching algorithm groups active listings by wanted item and follows the give-to-next direction. Proposal previews send listing IDs and versions. The database checks availability again before committing. The Node proxy and the direct Supabase client both use the same two database functions.

Lab 6 covers Riverpod. listingsProvider in lib/listing_store.dart loads the listings that the Listings and Matches tabs share, and proposalsProvider in lib/proposals/proposal_repository.dart loads the inbox. Screens watch them for loading, error and data, and refresh them after a change. DraftsNotifier in lib/drafts.dart holds the unfinished listings and saves them on the phone with SharedPreferences, as one JSON list for each account. Save draft creates or updates a draft, the Listings tab reads them, and the bin icon deletes one. Publishing a draft removes it from the phone.

## Verification limits

The included in-memory HTTP handler tests do not execute PostgreSQL. The account-flow widget test uses in-memory listings and a fake proposal repository. Run the multi-account suite separately against local Supabase and perform the real Android checks above before submission.

## Team interfaces and state transitions

- KAN-36. Listings.load returns active listings plus the caller's own rows. Listing.fromJson maps owner_id, have, want, status and version. Creation starts at version 1. An owner can withdraw an active listing. Only unanimous agreement commits it. Either change increments the version and invalidates affected pending trades.
- KAN-37. Lab7_Supabase_Auth covers signUp, signInWithPassword, currentUser and signOut. Login validates input before submitting. AccountGate listens for session changes. A different user ID gets a new navigator, so Back cannot expose the last user's proposal.
- KAN-38. Lecture 4 covers form fields and navigation. The layout lab covers scrollable lists. MarketScreen opens a preview before sending a proposal. findTrades emits ordered TradeParticipant objects. Each gives to the next, including the last person giving back to the first. ProposalRepository.create receives matching arrays of listing IDs and versions. list reads the inbox. respond records a decision. Pending becomes agreed after unanimous acceptance, declined after a rejection, or expired after a listing changes.
- KAN-39. For an independent direct demo, create a fresh book for a headset and a headset for a book using different accounts. Accept the preview and check availability from both accounts. For the three-person demo use the first three rows in fixtures.json. Use the fourth row to demonstrate competition. Keep the shared demo data separate from the disposable SQL test.

## December 24 checks

The isolated database suite passed four scenarios with synthetic identities. It also checks that an existing legacy row survives migration. The APK uses the same Flutter and Android source as the tested D-drive copy. See the packaged check logs. No real customer details, passwords or admin keys are needed for the isolated suite.

Open checks include confirmed user sign-in after restart, logout followed by Back on Android, account switching on the device, both hosted trade demos, a clean checkout build and the instructor's upload requirements. Record any failure with its Jira key and steps.
