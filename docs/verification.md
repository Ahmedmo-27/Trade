# Trade demonstration and acceptance checks

The app talks only to the Node server, which keeps its data in Supabase. The shared Trade project already has the migrations up to extra cash. README.md covers the newer ones for photos and trader profiles. Do not rerun them there, and do not use supabase db push, because its recorded version numbers differ from the filenames. The app uses app_listings, proposals and app_proposal_participants. Earlier listings and proposals remain in separate legacy tables and will not appear in this client. Use the fresh installation instructions below only for a separate test database.

Source base is GitHub 8df8916 plus the changes in this package. Use a clean Supabase test project. Keep the earlier database and its listings untouched. Run the migrations in name order. Unless a check says otherwise, enter the same area for every listing, because Matches needs a place in common.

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
| Create an account. | First name, last name and a mobile number that works on WhatsApp are required. |
| Confirm or accept a trade from an account with no usable mobile number. | The app asks for the names and number. Cancel sends nothing. |
| Open the trade before and after the last person accepts. | Names show from the start. Phone numbers and Message on WhatsApp appear only once it is Agreed. The button opens a chat with that trader. |
| Tap Mark as done from each account. | The trade stays Agreed and counts who is done. After the last one it shows Done. |

Done is worked out from the receipts. The database status stays agreed, so older builds can still open the inbox. An agreed trade cannot be cancelled in the app.

## Marketplace (30 December)

Listings works like a classifieds app, with a wanted item in place of a price. A listing stores its subcategory, and itemGroups in lib/item_details.dart gives its main category. searchListings in lib/listing.dart filters the loaded rows on the phone.

A trader can offer an item on any listing, and the owner accepts or declines. The Matches tab still finds only trades where everyone gets what they asked for, and the database still requires that of a three-person trade.

| Check | Expected observation |
| --- | --- |
| Search for a word, open a main category, then a subcategory. Press Back. | The count and cards follow each choice. Back returns to all categories. |
| Filter by an area and Wants something I have. | Only listings there whose owner wants one of your items remain. |
| Open another trader's listing that wants something else. Tap Offer a trade, pick an item and confirm. Accept from the other account. | The trade is Agreed and both listings leave the marketplace. |

## Two locations (30 December)

A listing says where the owner is (area) and, optionally, where they are going (destination). The Matches tab needs every pair in a trade to share one of these places. A listing with no place still matches. The Account tab holds the user's location and up to ten places they are willing to go, which only extend that user's own Matches. findTrades in lib/listing.dart checks this on the phone. The database does not, so older builds keep working. An offer made from Listings can go to anyone.

| Check | Expected observation |
| --- | --- |
| List a camera for any phone in Maadi, going to Dokki. From another account list a phone for any camera in Dokki. | Both accounts see a direct match. |
| Change the phone's area to Heliopolis. | The match disappears from both accounts. Offer a trade still works from Listings. |
| Type part of a listed area in either field. | The area is suggested, and tapping it fills the field. A new area can also be typed. |

## Guests (30 December)

The app opens on the marketplace without an account. Guests can browse, search and open listings. Posting an item, offering a trade, Matches, Proposals and Account ask them to sign in. The database lets guests read active listings only.

| Check | Expected observation |
| --- | --- |
| Sign out, then search and open a listing. | Listings and details load without an account. |
| Tap New listing, then Offer a trade on a listing. | Both open the sign-in form. Back returns to browsing. |

## Favorites, reports, blocking and chat (31 December)

Favorites, blocks, messages and reports are separate tables with Row Level Security in 20261231000000_community.sql. lib/community.dart is the interface to them, and test/fake_community.dart replaces it in tests.

| Check | Expected observation |
| --- | --- |
| Tap the heart on an item, then open Saved. Try it as a guest. | The item is in Saved, also on another phone with the same account. A guest is asked to sign in. |
| Send an offer and open Chat from both accounts. | Messages appear on both phones without refreshing, within a few seconds. A third account cannot read them. |
| Decline the offer and open Chat. | The messages remain, but nobody can write. |
| Block a trader from a listing or a chat. | Neither account sees the other's listings. Shared pending offers expire. Unblock is in Account. |
| Report a listing, then open Account as an admin. | Reports lists it. Remove listing withdraws it. Other accounts have no Reports entry. |

## Trader profiles

Signed-in traders see each other's name, photo, active listings and how many people reported them. trader_profile in 20261231230000_trader_profiles.sql returns only that: never the phone number, who reported them or why. The count includes reports no admin has reviewed. Run the migration, then deploy the server, then release the app. Without the first two the app shows Trader 2 and so on.

| Check | Expected observation |
| --- | --- |
| Open a trade and its chat before anyone accepts. | Real names, and photos where one is set. No phone number. |
| Tap a trader on a listing, a trade or a chat message. | Their profile shows the reports and active listings. From a listing, their other items can be offered on. |
| Report the same trader twice from one account, then once from another. | The profile says Reported by 2 traders. |
| Open a listing as a guest. | There is no link to the owner. |

## Code walkthrough

Lab 7 covers the email forms, sign-up, password login, and logout. Login pushes a new registration route. A registration without a session returns to the login screen with the email filled in. AccountGate observes the session and replaces the whole navigator on an account change.

Lecture 6 distinguishes short-lived widget state from shared state. The selected tab, validation messages and pending button state belong to their widgets. Api in lib/api.dart owns the shared session. Listings uses an interface so tests can replace the database with an in-memory list.

Lecture 5 covers HTTP and JSON. Listing.fromJson parses rows. The matching algorithm groups active listings by wanted item and follows the give-to-next direction. Proposal previews send listing IDs and versions. The database checks availability again before committing. The app sends every request to the Node server with the http package, and the server calls the database functions.

Lab 6 covers Riverpod. listingsProvider in lib/listing_store.dart loads the listings that the Listings and Matches tabs share, and proposalsProvider in lib/proposals/proposal_repository.dart loads the inbox. Screens watch them for loading, error and data, and refresh them after a change. DraftsNotifier in lib/drafts.dart holds the unfinished listings and saves them on the phone with SharedPreferences, as one JSON list for each account. Save draft creates or updates a draft, the Listings tab reads them, and the bin icon deletes one. Publishing a draft removes it from the phone.

## Verification limits

The included in-memory HTTP handler tests do not execute PostgreSQL. The account-flow widget test uses in-memory listings and a fake proposal repository. Run the multi-account suite separately against local Supabase and perform the real Android checks above before submission.

## Team interfaces and state transitions

- KAN-36. Listings.load returns active listings plus the caller's own rows. Listing.fromJson maps owner_id, have, want, status and version. Creation starts at version 1. An owner can withdraw an active listing. Only unanimous agreement commits it. Either change increments the version and invalidates affected pending trades.
- KAN-37. Lab7_Supabase_Auth covers the same steps. Here lib/api.dart sends them to the Node server, which calls Supabase Auth, and keeps the session on the phone with SharedPreferences. Login validates input before submitting. AccountGate listens for session changes. A different user ID gets a new navigator, so Back cannot expose the last user's proposal.
- KAN-38. Lecture 4 covers form fields and navigation. The layout lab covers scrollable lists. MarketScreen opens a preview before sending a proposal. findTrades emits ordered TradeParticipant objects. Each gives to the next, including the last person giving back to the first. ProposalRepository.create receives matching arrays of listing IDs and versions. list reads the inbox. respond records a decision. Pending becomes agreed after unanimous acceptance, declined after a rejection, or expired after a listing changes.
- KAN-39. For an independent direct demo, create a fresh book for a headset and a headset for a book using different accounts. Accept the preview and check availability from both accounts. For the three-person demo use the first three rows in fixtures.json. Use the fourth row to demonstrate competition. Keep the shared demo data separate from the disposable SQL test.

## December 24 checks

The isolated database suite passed four scenarios with synthetic identities. It also checks that an existing legacy row survives migration. The APK uses the same Flutter and Android source as the tested D-drive copy. See the packaged check logs. No real customer details, passwords or admin keys are needed for the isolated suite.

Open checks include confirmed user sign-in after restart, logout followed by Back on Android, account switching on the device, both hosted trade demos, a clean checkout build and the instructor's upload requirements. Record any failure with its Jira key and steps.
