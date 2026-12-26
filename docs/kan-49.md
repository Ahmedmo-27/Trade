# KAN-49 · Live matching verification

[Task](https://miuegypt-team-io7wz2z6.atlassian.net/browse/KAN-49) · [Automated test](../tool/kan_49_test.dart) · [Test output](kan-49-results.txt) · [Matching logic](kan-47.md) · [Match screen](kan-46.md)

**Result on 26 December 2026** — Seven accounts passed all four checks each. The separate Flutter suite passed 42 tests. The live test exercised real local Supabase Auth, PostgREST 16.8 and PostgreSQL 18.6 with both project migrations. It used the app's listing store, Dart matcher and proposal repository. The shared hosted project, real email delivery and Android device were outside this run.

## Expected and observed results

Read each path from the signed-in owner to the next recipient. The last person gives back to the first. The two paths for Ahmed are separate options. Every initial result matched the expected paths on the first fetch and on refresh. The last two columns show the observed results after each change, which also matched the expected paths.

| Account | Have → Want | Expected at start | Observed on both loads | After Dina withdrew | After Mona and Omar agreed |
| --- | --- | --- | --- | --- | --- |
| Ahmed (A) | PlayStation → Camera | A→B→C and A→D | A→B→C and A→D | A→B→C | A→B→C |
| Mohamed (B) | Laptop → PlayStation | B→C→A | B→C→A | B→C→A | B→C→A |
| Sara (C) | Camera → Laptop | C→A→B | C→A→B | C→A→B | C→A→B |
| Dina (D) | Camera → PlayStation | D→A | D→A | None | None |
| Mona (M) | Book → Headset | M→O | M→O | M→O | None |
| Omar (O) | Headset → Book | O→M | O→M | O→M | None |
| Noor (N) | Pen → Bag | None | None | None | None |

Ahmed gives Mohamed the PlayStation. Mohamed gives Sara the laptop. Sara gives Ahmed the camera. The first three rows use the epic example. Dina represents the competing offer in [the team's fixtures](fixtures.json). Mona and Omar test a separate reciprocal pair. Noor has a real listing but no possible exchange.

The test checks the ID, version and original item for every participant. On withdrawal the owner saw the status change to `withdrawn` and the version increase by one. The direct proposal moved from `pending` to `agreed`. Each owner saw their listing change to `committed` and its version increase by one. None of those three listings appeared in later matches.

## Code walkthrough

Numbers refer to [tool/kan_49_test.dart](../tool/kan_49_test.dart). Jira defines the scenario. The course examples below explain the Dart patterns. The SDK and testing calls are project-specific verification code, kept separate from the app.

| Lines | What happens | Reference |
| --- | --- | --- |
| 1–13 | Import the real app classes and register one asynchronous scenario. It lives under `tool` so ordinary tests cannot create accounts. | Lecture 2 slide 10 introduces automated tests. The team uses Flutter's test runner. |
| 14–23 | Read configuration from the test process. Require a local IPv4 loopback address with a port and nonempty credentials before any signup. | Lecture 7 slide 38 covers validation. The environment and regular expression are test safeguards. |
| 25–28 | A timestamp separates signup names. Three maps keep track of sessions by name, original offers by name, and readable names by user ID. | Lecture 2 slide 31, Lecture 5 slide 12 |
| 30–38 | Create a separate client for each account, register cleanup, sign up and bind the returned ID to its own listing store. | Lecture 7 slide 22 illustrates signup with Firebase. This project uses its existing Supabase SDK. |
| 39–51 | Check the first user's visible listings before publishing. Publish through the app, read back the owner's row, verify its fields and save the original for later comparison. | Lecture 5 slide 10 covers awaiting requests. See [ListingStore](../lib/listing_store.dart). |
| 53–60 | Seed seven different accounts and check the number of distinct user IDs. | Lecture 2 slide 16 covers positional arguments. |
| 62–71 | Define the expected paths directly from the scenario, independently of the matcher. | Lecture 5 slide 12 covers lists and maps. |
| 73–89 | Fetch fresh data as each account, run `findTrades`, then check each participant's ID, version and item before recording the owner sequence. | Lecture 5 slide 36 and Lecture 6 slide 42 cover loops. |
| 91–96 | Compare the list of whole paths using `unorderedEquals`. Cards may move on screen. An extra card or a different order of people inside a path fails the comparison. Print each verified result. | Existing Flutter testing framework |
| 98–104 | Read a changed listing using its owner's account. Check the stored status and version increment. | The listing migration lets owners read their own inactive rows. |
| 106–113 | Load twice, withdraw Dina's listing, then check all seven users again. Ahmed still has his three-person exchange. | KAN-49 refresh and withdrawal checks |
| 115–129 | Use the IDs and versions in match order. Mona creates the proposal, Omar accepts, and both owners verify their committed listings. Recheck everyone. | Lecture 5 slide 37 covers building lists with a loop. See [proposal repository](../lib/proposals/supabase_proposal_repository.dart). |
| 133–149 | Each SDK client gets temporary storage for the sign-up flow. The three methods look up, save and remove a value by key. No session is stored on disk by this helper. | Supabase SDK test setup and the map concept from Lecture 5 slide 12 |

## Questions for the oral exam

**How do you know the matcher returned no duplicates?** The test compares all returned paths including their counts, without removing repeats. Two copies of A→D fail when only one is expected.

**Why log in separately for each person?** Database visibility depends on the account, and the first listing must belong to that viewer. Mohamed sees B→C→A. Sara sees C→A→B.

**Why read a withdrawn listing as its owner?** A different user may simply lose permission to see it. The owner's view proves the database stored the new status. Running the matcher on the owner's rows also proves the algorithm excludes it.

## Repeating the check

Use an empty disposable local Supabase with automatic signup confirmation and the two project migrations applied in order. The test creates seven accounts and writes listings and a proposal. Use a fresh instance for each run. The local address check cannot detect a port forwarded to a shared project.

Set the process environment variables `SUPABASE_URL` (in the form `http://127.0.0.1:54321`), `SUPABASE_PUBLISHABLE_KEY` (local client key) and `TRADE_TEST_PASSWORD` (fresh disposable password). No administrator key is required. With dependencies resolved, run the following from the project root.

```powershell
flutter test --no-pub --reporter expanded tool/kan_49_test.dart
flutter test --no-pub --reporter expanded
```

Dispose of the isolated instance after the run. The recorded run used local services with an ephemeral database and discarded all seven accounts afterward.
