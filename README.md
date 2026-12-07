# TavernEscrow — Non-Custodial Milestone Bounty Escrow & SHA-256 Receipts on Gno.land

**Track Target:** Gno.land Gnome Tavern Hackathon (DoraHacks)  
**Module:** `gno.land/r/tavernescrow/escrow` (`gno = "0.9"`, tested on `gno v1.8.1`)  
**Live Testnet Realm:** `<TESTNET_REALM_URL>`  
**Demo Video:** `<VIDEO_URL>`

> **Naming Compliance:** Project name (`TavernEscrow`) intentionally avoids starting with `"Gno"` per the Gnome Tavern hackathon naming policy.

TavernEscrow is a non-custodial Gno realm that locks `ugnot` per milestone, gates submissions behind sponsor approval with verified 64-hex SHA-256 deliverable digests, emits immutable cryptographic payout receipts (`AuditReceipt`), and renders a navigable multi-page UI directly through `gnoweb` (`Render`).

---

## Architecture & Value Flow

```mermaid
flowchart LR
    SP["Sponsor EOA"] -->|"1. CreateBounty + exact ugnot"| TR["TavernEscrow Realm"]
    TR -->|"Verify custody via ReadonlyBanker"| VAULT["Realm ugnot Escrow"]
    BLD["Builder EOA"] -->|"2. SubmitMilestone (URI + SHA-256)"| TR
    SP -->|"3a. ApproveAndPayMilestone"| TR
    SP -->|"3b. RejectSubmission -> MsOpen"| TR
    SP -->|"3c. RefundUnpaidMilestones (MsOpen only)"| TR
    TR -->|"4. Checks-Effects-Interactions + BankerTypeRealmSend"| BLDPAY["Builder Payout + AuditReceipt"]
    TR -->|"5. Render(path)"| GNOWEB["gnoweb UI (Home, Bounty, Receipts, Stats)"]
```

---

## Exported Realm API (`realm/escrow.gno`)

| Function | Mutating | Auth / Gate | Description |
|---|---|---|---|
| `CreateBounty(cur realm, title, summary, milestoneTitlesCSV, milestoneAmountsCSV) uint64` | Yes | `cur.Previous().IsUserCall()` + exact `OriginSend()` `ugnot` | Locks funds into the realm (1–10 milestones) and verifies realm bank custody via `NewReadonlyBanker()`. |
| `SubmitMilestone(cur realm, bountyID, milestoneIdx, artifactURI, artifactSha256)` | Yes | Any caller except `b.Sponsor` on `MsOpen` milestone | Attaches deliverable URI and validated 64-hex SHA-256 digest; moves milestone to `MsInReview`. |
| `ApproveAndPayMilestone(cur realm, bountyID, milestoneIdx) string` | Yes | `b.Sponsor` only on `MsInReview` milestone | Updates accounting first, records an immutable `AuditReceipt`, transfers exact `ugnot` via `BankerTypeRealmSend`, returns receipt digest. |
| `RejectSubmission(cur realm, bountyID, milestoneIdx, reason)` | Yes | `b.Sponsor` only on `MsInReview` milestone | Requires non-empty reason, clears submission fields, resets milestone to `MsOpen`. |
| `RefundUnpaidMilestones(cur realm, bountyID) int64` | Yes | `b.Sponsor` only on non-finalized bounty | Refunds only `MsOpen` milestones back to sponsor; never touches `MsPaid` or `MsInReview` funds. |
| `Render(path string) string` | No | Public | Renders Markdown pages for `gnoweb`. |
| `BountyCount()`, `ReceiptCount()`, `TotalEscrowedUgnot()`, `TotalPaidUgnot()`, `GetBountySummary(bountyID)`, `GetReceipt(receiptID)` | No | Public | Deterministic on-chain views and formatted summaries. |

---

## `gnoweb` Routes (`realm/render.gno`)

| Route (`Render(path)`) | View |
|---|---|
| `""` | Protocol totals (`Active Escrowed GNOT`, `Lifetime Paid GNOT`, bounty/receipt counts) and Bounties index table. |
| `"bounty/<id>"` | Full bounty details, milestone status/payout/receipt links, and copyable `gnokey maketx call` submit snippet. |
| `"receipts"` | Verifiable Payout Audit Receipts ledger with builder, payout, block height, and truncated digest. |
| `"receipt/<id>"` | Single `AuditReceipt` record with artifact URI, artifact SHA-256, block height, and canonical receipt SHA-256. |
| `"stats"` | Sponsor & builder leaderboards sorted deterministically via insertion sort (`sortAddrStats`). |
| Any invalid ID or unknown path | Sanitized notice page with link back home (never panics in `Render`). |

---

## Security & Design Guarantees

1. **Direct EOA Guard on Funding (`CreateBounty`):** Checks `cur.Previous().IsUserCall()` and validates `unsafe.OriginSend().AmountOf("ugnot")` matches the exact CSV milestone sum, paired with `banker.NewReadonlyBanker().GetCoin(cur.Address(), "ugnot") >= escrowedUgnot + sentUgnot`.
2. **Checks-Effects-Interactions Payouts:** `ApproveAndPayMilestone` and `RefundUnpaidMilestones` flip milestone statuses (`MsPaid` / `MsRefunded`), decrement `escrowedUgnot`, and append the `AuditReceipt` before invoking `banker.NewBanker(banker.BankerTypeRealmSend, cur).SendCoins(...)`.
3. **In-Review Protection:** `RefundUnpaidMilestones` skips `MsInReview` and `MsPaid` milestones so sponsors cannot claw back funds after a builder submits deliverables while work is under review.
4. **Canonical SHA-256 Receipts & Events:** `computeReceiptDigest` hashes `receiptID|bountyID|milestoneIdx|builder|amountUgnot|artifactSha256|blockHeight`, backed by structured `chain.Emit` events (`BountyCreated`, `MilestoneSubmitted`, `MilestonePaid`, `MilestoneRejected`, `BountyRefunded`).
5. **Markdown Injection Hardening:** `sanitizeMdCell` strips/escapes `|`, newlines, and backticks in user-supplied titles, summaries, URIs, and rejection reasons rendered into Markdown tables.

---

## Quickstart & Local Verification (Zero Cost)

### Run the Gno VM Test Suite (`gno v1.8.1`)

```bash
cd realm
gno test -v .
```

All **13/13** tests in `realm/escrow_test.gno` verify end-to-end multi-milestone flows, reject/resubmit, partial refunds, in-review protection, non-sponsor authorization rejections, self-submit blocking, double-approve blocking, malformed SHA-256/funding rejections, non-EOA proxy rejection, `MaxMilestones` (10) bounds, and all `gnoweb` `Render` routes.

### Run Local Dev Node & Preview (`gnodev`)

```bash
gnodev local -paths ./realm
```

Then open the local `gnoweb` URL shown in your terminal to browse `/r/tavernescrow/escrow`.

> Note: Before deploying to the public Gno.land testnet, update the namespace in `realm/gnomod.toml` and `realmLinkBase` / CLI snippet in `realm/render.gno` if deploying under your own registered `gno.land/r/<handle>/...` user namespace (see [SUBMISSION.md](SUBMISSION.md)).

---

## AI-Assisted Development Disclosure

Built during the Gnome Tavern hackathon window with local AI-assisted code generation and verification (`Bounty Team Local`), with all realm logic, state invariants, and 13 Gno VM tests compiled and executed locally against official `gnolang/gno v1.8.1`.

## License

MIT — see [LICENSE](LICENSE).
