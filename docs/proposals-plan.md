# Trade proposals: build plan (KAN-54, Ahmed Mostafa)

Written 17 Dec 2026 from the kickoff PDF, the live Jira board and `main` at `16d5ec1`.

## Which source wins

The PDF is out of date. Its issue IDs (KAN-4 to KAN-34) are no longer on the board. This plan follows Jira.

| Topic | PDF | Jira (used here) |
|---|---|---|
| Your work | "Developer 4", KAN-29 | KAN-54, with KAN-51, 45, 50 and 48 |
| Wants | Separate wish list from a catalog | Each listing has one `have` and one `want` text |
| Three-way agreement | All three tap Accept | Creator counts as accepted, the other two tap Accept |
| Feature work ends | 20 Dec | Integrate by 22 Dec, freeze 24 Dec, submit 25 Dec |

## What exists today

- `lib/main.dart`: Supabase initialisation and three placeholder tabs. One widget test.
- `flutter analyze` and `flutter test` pass.
- Nothing on `main` yet for the schema, sign-in, listings, matching or proposals.
- Added on 17 Dec, tested locally against a stand-in `listings` table:

| Ticket | Built | Still needed |
|---|---|---|
| KAN-51 | Models, repository interface, preview, tests | Display names (KAN-36, KAN-37) |
| KAN-45 | Migration, server, app repository | Ali's real `listings` table, KAN-41's text matching rule |
| KAN-50 | Inbox, detail, Proposals tab, tests | Sign-in (KAN-37), opening the preview from a match (KAN-46) |
| KAN-48 | 11 multi-account and race tests | A rerun on the real schema |

## Where each part of the stack is used

- **Flutter:** proposal models, repository, preview, inbox and detail screens.
- **Supabase:** tables, row-level security and two Postgres functions that do all proposal writes.
- **Node.js:** a thin server in `server/` that the app calls to create and answer proposals, plus the
  multi-account and race tests for KAN-48.

KAN-45 asks for Supabase transactions, and `supabase-js` cannot hold a transaction across several calls, so the
logic stays in Postgres. The server only checks the request shape and forwards the user's token:

| Request | Body | Postgres function |
|---|---|---|
| `GET /health` | none | none |
| `POST /proposals` | `{"listing_ids": [...], "versions": [...], "cash": 500}` (`cash` is optional) | `create_proposal(listing_ids, versions, cash)` |
| `POST /proposals/:id/respond` | `{"accept": true}` | `respond_to_proposal(proposal_id, accept)` |

The app calls `request_cash(proposal_id, cash)` in Supabase directly, like `confirm_received`.

Both POST requests need `Authorization: Bearer <Supabase access token>`. Argument names must match the SQL
exactly, because Supabase finds functions by argument name. The app reads proposals straight from Supabase.

## Contract to agree with Ali and Michael first

Ali owns the schema (KAN-36). Propose this to him:

**`proposals`**: `id`, `creator_id`, `status` (`pending`, `agreed`, `declined`, `expired`), `status_reason`,
`cycle_key`, `created_at`, `updated_at`

**`proposal_participants`**: `proposal_id`, `position`, `user_id`, `listing_id`, `listing_version`, `item`,
`decision` (`pending`, `accepted`, `declined`), `decided_at`

- One participant row holds the decision and the ordered listing reference, so no extra tables are needed.
- `item` is a copy of the listing's `have`, so old proposals stay correct after a listing is edited.
- Order: the owner at position `i` gives to the owner at position `i + 1`, and the last gives to the first.
- `cycle_key` is the listing IDs rotated so the smallest is first. A unique index on it where
  `status = 'pending'` blocks duplicates.
- **Gap:** no ticket provides display names. "Ahmed gives PlayStation to Mohamed" needs a `profiles` table or
  similar. Ask Ali to add it to KAN-36 and fill it at sign-up in KAN-37.
- **Gap:** `listing_version` is only safe if the database raises it on every edit. Ask Ali for a trigger, and for
  a rule that stops owners editing a `committed` listing or setting it back to `active`.
- Michael's match result (KAN-44, KAN-46) must supply ordered listing IDs, versions, owners and items.

## Build steps

### 1. KAN-51 (D1): states and preview. Due 17 Dec, can start now

Files: `lib/proposals/proposal.dart`, `proposal_repository.dart`, `proposal_preview_screen.dart`,
`test/proposals/proposal_preview_test.dart`

- Models, plus a repository interface with `create`, `list` and `respond`, and a mock version.
- The preview lists every transfer and highlights what the signed-in user gives and receives.
- Document the state rules: creator auto-accepts, everyone must agree, one decline closes, stale data expires.
- **Tests:** Cancel makes no call. A double tap on Confirm calls `create` once with ordered IDs and versions.
  Cover both a direct and a three-way match.

### 2. KAN-45 (D2): secure creation and decisions. Due 20 Dec, needs KAN-36

Files: one new migration under `supabase/migrations/`, `lib/proposals/supabase_proposal_repository.dart`.
The repository sends writes to the server, at the `SERVER_URL` build setting.

`create_proposal(listing_ids, versions)`:
1. Lock the listings in ID order.
2. Check that there are 2 or 3 distinct owners, that the caller is one of them, that every listing is active at
   the given version, and that each `have` matches the next `want`. Normalise exactly as KAN-41 does.
3. Insert the proposal and participants with the creator accepted. If the same cycle is already pending, return
   that proposal, which makes a retry safe. If another participant created it, the caller is still undecided, so
   the app must open it for a response and not say "sent".

`respond_to_proposal(proposal_id, accept)`:
1. Lock the listings in ID order, **then** the proposal. The reverse order can deadlock two final approvals
   that share a listing.
2. Reject callers who are not participants, have already decided, or whose proposal is closed.
3. Decline closes the proposal and leaves listings active.
4. The final accept rechecks listings, marks the proposal `agreed`, then marks the listings `committed`.
5. If a listing is stale, set `expired` and **return** that status. Raising an error would roll the change back.

Also:
- A trigger on listing version or status changes expires other pending proposals that use the listing. It covers
  edits, withdrawals and competing trades. Agree it with Abdelrhman, because KAN-42 mentions it too.
- Participants can read their proposals. Nobody can write to the tables directly, only through the functions.
- Use a helper function for the participant check, because a policy that queries its own table recurses.
- Both functions take the user from `auth.uid()`, never from a parameter.
- With direct writes blocked, both functions and the trigger function must be `security definer` with
  `set search_path = ''`. Supabase lets everyone call new functions by default, so revoke execute from `public`
  and `anon`, then grant the two proposal functions to `authenticated`.
- The `proposal_id` argument has the same name as a column. Write `respond_to_proposal.proposal_id` in the SQL, or
  Postgres reports it as ambiguous.
- The trigger must lock the proposals it expires in ID order. Otherwise two unrelated trades that expire the same
  two proposals can deadlock.

### 3. KAN-50 (D3): inbox and response screen. Due 22 Dec, needs KAN-45 and KAN-46

Files: `lib/proposals/proposals_screen.dart`, `proposal_detail_screen.dart`, their widget tests, and the
Proposals tab in `lib/main.dart`

- Sent and received lists with status, pull to refresh, and loading, empty, error and retry states.
- Detail shows each transfer and decision. Accept and Decline appear only for a recipient who has not decided.
- Declined and expired proposals show the reason and have no actions.
- After a failed request, reload before offering retry, because the decision may have been saved.
- Connect Michael's match callback to the preview.
- Update `test/widget_test.dart`, which checks the placeholder text this replaces.

### 4. KAN-48 (D4): competing proposals and privacy. Due 23 Dec, needs KAN-50

Files: `server/e2e/proposals.test.mjs`, in the existing `server` package. Signs up
four new accounts per run on a local database, with the publishable key and never the service-role key.

- Direct trade and three-way trade both reach `agreed`. Three-way stays `pending` after one recipient accepts.
- Decline leaves every listing active, and a fresh proposal can then be agreed.
- The fourth account cannot read or vote, and direct table writes fail.
- A second vote is rejected.
- An edited or withdrawn listing blocks agreement.
- Two final approvals sharing a listing, run together about 20 times: exactly one commits each time, with no
  partial updates.

## Schedule

| Date | Work |
|---|---|
| 17 Dec | Agree the contract with Ali and Michael. Build KAN-51 on mocks |
| 18 to 20 Dec | KAN-45. Draft the SQL before KAN-36 merges |
| 20 to 22 Dec | KAN-50. Build on mocks early, because Ali's KAN-38 is also due 22 Dec and needs it |
| 23 Dec | KAN-48 |
| 24 Dec | Freeze, fixes only |

Use one branch and PR per ticket, for example `feature/KAN-51-proposal-preview`, and link the PR in Jira.

## Risks

- **KAN-36 is the blocker.** It is due today and nothing is on `main`. KAN-45 is only
  tested against a stand-in until it lands.
- **A test database is needed.** Either Ali shares a Supabase test project, or you run one locally with Docker.
  The local route works: see the README.
- **The server has no host or owner, and no ticket covers it.** Until it is hosted, creating and answering
  proposals only works while someone runs it on a machine the phone can reach.
- **KAN-38 and KAN-50 share a due date,** so any slip in KAN-50 delays integration.

## Left out

Chat, push notifications, live updates, counter-offers, trades of four or more, and handover tracking. No ticket
asks for them, and KAN-50 only needs updates on refresh.
