# SUBMISSION: TavernEscrow (Gno.land Gnome Tavern)

- **Hackathon:** Gno.land — *Gnome Tavern Hackathon* (DoraHacks)
- **URL:** https://dorahacks.io/hackathon/gnome-tavern/detail
- **Deadline:** Dec 17/18, 2026 (confirm exact cutoff on DoraHacks detail page)
- **Prize Pool:** `$40,000 GNOT` (`$10,000` upfront across 16 winners + `$30,000` Builder Retention)
- **Naming Compliance:** Project is named **`TavernEscrow`** (explicitly does **not** start with `"Gno"` per Gnome Tavern rules).
- **Public GitHub repo slot:** `https://github.com/MGuneid/tavern-escrow`
- **Live Gno.land testnet deployment slot:** `<TESTNET_REALM_URL>`
- **Demo video slot (`<= 3 min`):** `<VIDEO_URL>`

---

## Ready-to-Paste DoraHacks Submission Answers

1. **Project Name:**
   `TavernEscrow`
2. **One-Line Tagline:**
   `On-chain milestone bounty escrow on Gno.land locking exact ugnot payouts behind SHA-256 deliverable receipts and native gnoweb audit trails.`
3. **Problem & Solution:**
   `Open-source bounties and hackathon micro-grants often suffer from off-chain spreadsheet tracking, disputes over partial deliverables, and unclear proof of what artifact actually triggered payment. TavernEscrow moves the entire bounty lifecycle into a deterministic Gno realm: sponsors lock exact ugnot across 1–10 milestones (strictly single-coin ugnot with overflow and per-bounty solvency guards), builders attach deliverable URIs alongside a validated 64-hex SHA-256 hash, sponsors approve or reject cleanly, and every payout mints a canonical on-chain AuditReceipt hash rendered directly in gnoweb.`
4. **Why Gno.land & Architecture Highlights:**
   - **Native `ugnot` Escrow Custody & Per-Bounty Solvency:** Uses `cur.Previous().IsUserCall()`, exact single-coin `unsafe.OriginSend()`, `banker.NewReadonlyBanker()`, and `banker.NewBanker(banker.BankerTypeRealmSend, cur)` under strict Checks-Effects-Interactions ordering, `int64` overflow caps, and per-bounty solvency checks so milestone balances can never be over-allocated or double-paid.
   - **In-Review Refund Separation:** `RefundUnpaidMilestones` only refunds `MsOpen` milestones directly, never sweeping `MsInReview` or `MsPaid` funds (note: the open-submission MVP permits any non-sponsor submission, and sponsors may explicitly call `RejectSubmission` before `RefundUnpaidMilestones`).
   - **Native `gnoweb` UI:** Zero external frontend servers required — `Render("")`, `Render("bounty/<id>")`, `Render("receipts")`, `Render("receipt/<id>")`, and `Render("stats")` serve sanitized Markdown dashboards (`sanitizeMdCell` / `sanitizeMdCode`, dynamic `runtime.CurrentRealm().PkgPath()` routing, safe huge-ID bounds) directly on-chain.
   - **Verified Quality:** Backed by 17 passing `gno test -v .` tests and clean `gno lint .` on official Gno `v1.8.1` covering solvency, overflow & stray-coin defense, Markdown hardening, access control, edge-case boundaries, and every `gnoweb` route.
5. **Links to Fill Before Submitting:**
   - **GitHub Repository:** `https://github.com/MGuneid/tavern-escrow`
   - **Deployed Gno.land Testnet Realm (`gnoweb` URL):** `<TESTNET_REALM_URL>`
   - **Demo Video (<= 3 min):** `<VIDEO_URL>`

---

## Owner Testnet Deployment Guide (`$0` Cost — Testnet Only)

Gnome Tavern requires a **real live Gno.land testnet deployment link** (undeployed repos or mockups are disqualified). Run these steps with your testnet key before submitting:

1. **Create/fund a testnet key with free testnet `ugnot`:**
   ```bash
   gnokey add <mykey>
   # Claim free testnet GNOT from the official Gno.land testnet faucet for your address.
   # If required on the target testnet, register your @handle namespace via r/sys/users.
   ```

2. **Point package path to your deployed address (`gno.land/r/<your-g1-address>/escrow`):**
   Because the package clause is `package escrow`, the final path segment MUST be `escrow` (`gno lint` fails with `gnoPackageNameMismatchError` otherwise), and using your funded `g1...` address namespace avoids needing prior `r/sys/users` handle registration:
   - Update `module = "gno.land/r/<your-g1-address>/escrow"` in `realm/gnomod.toml` and `realmAddr()` in `realm/escrow_test.gno` (`render.gno` derives links and CLI snippets automatically via `unsafe.CurrentRealm().PkgPath()`).
   - Re-run `gno lint . && gno test -v .` in `./realm` before deploying.

3. **Deploy the realm to Gno.land testnet (`addpkg`):**
   ```bash
   gnokey maketx addpkg \
     -pkgpath "gno.land/r/<your-g1-address>/escrow" \
     -pkgdir ./realm \
     -gas-fee 1000000ugnot \
     -gas-wanted 10000000 \
     -broadcast \
     -chainid <testnet-chain-id> \
     -remote <testnet-rpc-url> \
     <mykey>
   ```

4. **Seed one live testnet workflow so `gnoweb` showcases real data:**
   ```bash
   # 1) Sponsor calls CreateBounty attaching exact 2000000ugnot for two 1000000ugnot milestones:
   gnokey maketx call -pkgpath "gno.land/r/<your-g1-address>/escrow" \
     -func CreateBounty \
     -args "SDK Doc Check" -args "Verify CLI examples on testnet" \
     -args "Draft Guide,Fix Snippets" -args "1000000,1000000" \
     -send 2000000ugnot -gas-fee 1000000ugnot -gas-wanted 5000000 \
     -broadcast -chainid <testnet-chain-id> -remote <testnet-rpc-url> <mykey>

   # 2) Builder wallet submits Milestone 0 with a 64-hex SHA-256 digest:
   gnokey maketx call -pkgpath "gno.land/r/<your-g1-address>/escrow" \
     -func SubmitMilestone \
     -args 1 -args 0 -args "https://github.com/<user>/tavern-escrow/pull/1" \
     -args "a1b2c3d4e5f60718293a4b5c6d7e8f9011223344556677889900aabbccddeeff" \
     -gas-fee 1000000ugnot -gas-wanted 5000000 \
     -broadcast -chainid <testnet-chain-id> -remote <testnet-rpc-url> <builder_key>

   # 3) Sponsor approves Milestone 0 to mint Audit Receipt #1 and transfer 1.000000 GNOT:
   gnokey maketx call -pkgpath "gno.land/r/<your-g1-address>/escrow" \
     -func ApproveAndPayMilestone -args 1 -args 0 \
     -gas-fee 1000000ugnot -gas-wanted 5000000 \
     -broadcast -chainid <testnet-chain-id> -remote <testnet-rpc-url> <mykey>
   ```

5. **Grab your live `<TESTNET_REALM_URL>`:**
   Verify `<gnoweb-host>/r/<your-g1-address>/escrow`, `:bounty/1`, `:receipts`, `:receipt/1`, and `:stats` render cleanly with real on-chain totals and paste the root URL into `README.md` and DoraHacks.

---

## Demo Video Script & Shot List (2 min 20 sec, max 3 min)

Prep: have your deployed `gnoweb` page open plus one clean terminal tab (never show private keys or mnemonics).

| Time | Screen / Action | Narration / Proof Point |
|---|---|---|
| `0:00–0:20` | Open deployed `<TESTNET_REALM_URL>` (`Render("")`). Show `TavernEscrow` header, Protocol Totals table, and funded Bounty #1 row. | "TavernEscrow is an on-chain milestone bounty escrow built on Gno.land. Sponsors lock exact `ugnot` into a realm and every payout produces a verifiable SHA-256 audit receipt rendered directly in `gnoweb`." |
| `0:20–0:55` | Click `[Inspect]` -> `:bounty/1`. Point to Funded/Paid/Refunded summary, the Milestones table showing `Paid` + `[Receipt #1]`, and the `gnokey maketx call` submit snippet. | "Here is Bounty #1 on testnet: Milestone 0 moved from Open to InReview when a builder submitted an artifact URI and 64-hex SHA-256 digest, and approving it released exact `ugnot` via `BankerTypeRealmSend`." |
| `0:55–1:30` | Click `[Audit Receipts]` (`:receipts`), then click `#1` (`:receipt/1`). Highlight `Artifact SHA-256`, `Block Height`, and `Canonical Receipt SHA-256`. | "Each approved milestone permanently writes an immutable `AuditReceipt` tying sponsor, builder, payout, block height, and deliverable digest into one canonical SHA-256 fingerprint." |
| `1:30–1:55` | Click `[Leaderboard]` (`:stats`). Show Top Builders Earned & Top Sponsors Funded tables. Briefly show `realm/escrow.gno` `RefundUnpaidMilestones` / EOA guard. | "The native leaderboard tracks paid builders and sponsors on-chain, while `RefundUnpaidMilestones` lets sponsors reclaim unstarted `MsOpen` milestones without sweeping `MsInReview` submissions." |
| `1:55–2:20` | Switch to terminal and run `gno test -v .` showing **17/17 PASS**. | "All 17 Gno VM unit and regression tests pass — covering solvency, overflow defense, Markdown hardening, access control, non-EOA proxy rejection, and all `gnoweb` routes. Thanks for watching!" |
