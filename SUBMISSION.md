# SUBMISSION: TavernEscrow (Gno.land Gnome Tavern)

- **Hackathon:** Gno.land — *Gnome Tavern Hackathon* (DoraHacks)
- **URL:** https://dorahacks.io/hackathon/gnome-tavern/detail
- **Deadline:** Dec 17/18, 2026 (confirm exact cutoff on DoraHacks detail page)
- **Prize Pool:** `$40,000 GNOT` (`$10,000` upfront across 16 winners + `$30,000` Builder Retention)
- **Naming Compliance:** Project is named **`TavernEscrow`** (explicitly does **not** start with `"Gno"` per Gnome Tavern rules).
- **Public GitHub repo slot:** `<GITHUB_REPO_URL>`
- **Live Gno.land testnet deployment slot:** `<TESTNET_REALM_URL>`
- **Demo video slot (`<= 3 min`):** `<VIDEO_URL>`

---

## Ready-to-Paste DoraHacks Submission Answers

1. **Project Name:**
   `TavernEscrow`
2. **One-Line Tagline:**
   `Non-custodial milestone bounty escrow on Gno.land locking exact ugnot payouts behind SHA-256 deliverable receipts and native gnoweb audit trails.`
3. **Problem & Solution:**
   `Open-source bounties and hackathon micro-grants often suffer from off-chain spreadsheet tracking, disputes over partial deliverables, and unclear proof of what artifact actually triggered payment. TavernEscrow moves the entire bounty lifecycle into a deterministic Gno realm: sponsors lock exact ugnot across 1–10 milestones, builders attach deliverable URIs alongside a validated 64-hex SHA-256 hash, sponsors approve or reject cleanly, and every payout mints a canonical on-chain AuditReceipt hash rendered directly in gnoweb.`
4. **Why Gno.land & Architecture Highlights:**
   - **Native `ugnot` Escrow Custody:** Uses `cur.Previous().IsUserCall()`, `unsafe.OriginSend()`, `banker.NewReadonlyBanker()`, and `banker.NewBanker(banker.BankerTypeRealmSend, cur)` under strict Checks-Effects-Interactions ordering so milestone balances can never be over-allocated or double-paid.
   - **In-Review Builder Protection:** `RefundUnpaidMilestones` only refunds `MsOpen` milestones, leaving `MsInReview` work protected from last-second sponsor clawbacks.
   - **Native `gnoweb` UI:** Zero external frontend servers required — `Render("")`, `Render("bounty/<id>")`, `Render("receipts")`, `Render("receipt/<id>")`, and `Render("stats")` serve sanitized Markdown dashboards directly on-chain.
   - **Verified Quality:** Backed by 13 passing `gno test -v .` tests on official Gno `v1.8.1` covering solvency, access control, edge-case boundaries, and every `gnoweb` route.
5. **Links to Fill Before Submitting:**
   - **GitHub Repository:** `<GITHUB_REPO_URL>`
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

2. **Point package path to your deployed namespace (if deploying under `r/<handle>/tavernescrow`):**
   - Update `module = "gno.land/r/<handle>/tavernescrow"` in `realm/gnomod.toml`.
   - Update `const realmLinkBase = "/r/<handle>/tavernescrow"` and the CLI submit example in `realm/render.gno` (plus `realmAddr()` in `realm/escrow_test.gno`), then re-run `gno test -v .`.

3. **Deploy the realm to Gno.land testnet (`addpkg`):**
   ```bash
   gnokey maketx addpkg \
     -pkgpath "gno.land/r/<handle>/tavernescrow" \
     -pkgdir ./realm \
     -gas-fee 1000000ugnot \
     -gas-wanted 5000000 \
     -broadcast \
     -chainid <testnet-chain-id> \
     -remote <testnet-rpc-url> \
     <mykey>
   ```

4. **Seed one live testnet workflow so `gnoweb` showcases real data:**
   ```bash
   # 1) Sponsor calls CreateBounty attaching exact 2000000ugnot for two 1000000ugnot milestones:
   gnokey maketx call -pkgpath "gno.land/r/<handle>/tavernescrow" \
     -func CreateBounty \
     -args "SDK Doc Check" -args "Verify CLI examples on testnet" \
     -args "Draft Guide,Fix Snippets" -args "1000000,1000000" \
     -send 2000000ugnot -gas-fee 1000000ugnot -gas-wanted 2000000 \
     -broadcast -chainid <testnet-chain-id> -remote <testnet-rpc-url> <mykey>

   # 2) Builder wallet submits Milestone 0 with a 64-hex SHA-256 digest:
   gnokey maketx call -pkgpath "gno.land/r/<handle>/tavernescrow" \
     -func SubmitMilestone \
     -args 1 -args 0 -args "https://github.com/<user>/tavern-escrow/pull/1" \
     -args "a1b2c3d4e5f60718293a4b5c6d7e8f9011223344556677889900aabbccddeeff" \
     -gas-fee 1000000ugnot -gas-wanted 2000000 \
     -broadcast -chainid <testnet-chain-id> -remote <testnet-rpc-url> <builder_key>

   # 3) Sponsor approves Milestone 0 to mint Audit Receipt #1 and transfer 1.000000 GNOT:
   gnokey maketx call -pkgpath "gno.land/r/<handle>/tavernescrow" \
     -func ApproveAndPayMilestone -args 1 -args 0 \
     -gas-fee 1000000ugnot -gas-wanted 2000000 \
     -broadcast -chainid <testnet-chain-id> -remote <testnet-rpc-url> <mykey>
   ```

5. **Grab your live `<TESTNET_REALM_URL>`:**
   Verify `<gnoweb-host>/r/<handle>/tavernescrow`, `:bounty/1`, `:receipts`, `:receipt/1`, and `:stats` render cleanly with real on-chain totals and paste the root URL into `README.md` and DoraHacks.

---

## Demo Video Script & Shot List (2 min 20 sec, max 3 min)

Prep: have your deployed `gnoweb` page open plus one clean terminal tab (never show private keys or mnemonics).

| Time | Screen / Action | Narration / Proof Point |
|---|---|---|
| `0:00–0:20` | Open deployed `<TESTNET_REALM_URL>` (`Render("")`). Show `TavernEscrow` header, Protocol Totals table, and funded Bounty #1 row. | "TavernEscrow is a non-custodial milestone bounty escrow built on Gno.land. Sponsors lock exact `ugnot` into a realm and every payout produces a verifiable SHA-256 audit receipt rendered directly in `gnoweb`." |
| `0:20–0:55` | Click `[Inspect]` -> `:bounty/1`. Point to Funded/Paid/Refunded summary, the Milestones table showing `Paid` + `[Receipt #1]`, and the `gnokey maketx call` submit snippet. | "Here is Bounty #1 on testnet: Milestone 0 moved from Open to InReview when a builder submitted an artifact URI and 64-hex SHA-256 digest, and approving it released exact `ugnot` via `BankerTypeRealmSend`." |
| `0:55–1:30` | Click `[Audit Receipts]` (`:receipts`), then click `#1` (`:receipt/1`). Highlight `Artifact SHA-256`, `Block Height`, and `Canonical Receipt SHA-256`. | "Each approved milestone permanently writes an immutable `AuditReceipt` tying sponsor, builder, payout, block height, and deliverable digest into one canonical SHA-256 fingerprint." |
| `1:30–1:55` | Click `[Leaderboard]` (`:stats`). Show Top Builders Earned & Top Sponsors Funded tables. Briefly show `escrow.go` `RefundUnpaidMilestones` / EOA guard. | "The native leaderboard tracks paid builders and sponsors on-chain, while `RefundUnpaidMilestones` lets sponsors reclaim unstarted `MsOpen` milestones without ever touching `MsInReview` work." |
| `1:55–2:20` | Switch to terminal and run `gno test -v .` showing **13/13 PASS** in `0.7s`. | "All 13 Gno VM unit and security tests pass — covering solvency, access control, non-EOA proxy rejection, and all `gnoweb` routes. Thanks for watching!" |
