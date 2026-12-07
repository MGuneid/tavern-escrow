package escrow

import (
	"chain"
	"chain/banker"
	"strings"
	"testing"
)

const sampleSha = "a1b2c3d4e5f60718293a4b5c6d7e8f9011223344556677889900aabbccddeeff"
const sampleSha2 = "ffeeddccbbaa0099887766554433221109f8e7d6c5b4a39281706f5e4d3c2b1a"

func resetStateForTest(cur realm) {
	nextBountyID = 1
	nextReceiptID = 1
	bounties = nil
	receipts = nil
	escrowedUgnot = 0
	totalPaidUgnot = 0
}

func realmAddr() address {
	return chain.PackageAddress("gno.land/r/tavernescrow/escrow")
}

func sponsorAddr() address {
	return chain.PackageAddress("test/sponsor1")
}

func builder1Addr() address {
	return chain.PackageAddress("test/builder1")
}

func builder2Addr() address {
	return chain.PackageAddress("test/builder2")
}

func attackerAddr() address {
	return chain.PackageAddress("test/attacker")
}

func fundBountyAs(cur realm, sponsor address, title, summary, titles, amounts string, sendUgnot int64) uint64 {
	rAddr := realmAddr()
	if sendUgnot > 0 {
		testing.IssueCoins(rAddr, chain.NewCoins(chain.NewCoin(DenomUgnot, sendUgnot)))
	}
	testing.SetRealm(testing.NewUserRealm(sponsor))
	testing.SetOriginCaller(sponsor)
	testing.SetOriginSend(chain.NewCoins(chain.NewCoin(DenomUgnot, sendUgnot)))
	return CreateBounty(cross(cur), title, summary, titles, amounts)
}

func assertPanics(t *testing.T, fn func()) {
	t.Helper()
	if r := revive(fn); r == nil {
		t.Fatalf("expected abort/panic, but call succeeded")
	}
}

func assertLocalPanics(t *testing.T, fn func()) {
	t.Helper()
	defer func() {
		if recover() == nil {
			t.Fatalf("expected local panic, but call succeeded")
		}
	}()
	fn()
}

func assertSolvency(t *testing.T) {
	t.Helper()
	held := banker.NewReadonlyBanker().GetCoin(realmAddr(), DenomUgnot)
	if held < escrowedUgnot {
		t.Fatalf("solvency breach: held=%d < escrowed=%d", held, escrowedUgnot)
	}
}

func TestHappyPathTwoMilestones(cur realm, t *testing.T) {
	resetStateForTest(cur)
	sp := sponsorAddr()
	b1 := builder1Addr()
	b2 := builder2Addr()

	id := fundBountyAs(
		cur,
		sp,
		"Solana FX Verifier",
		"Build a deterministic verification module.",
		"Core API, Test Suite",
		"1500000, 2500000",
		4_000_000,
	)
	if id != 1 || BountyCount() != 1 {
		t.Fatalf("unexpected id=%d count=%d", id, BountyCount())
	}
	if TotalEscrowedUgnot() != 4_000_000 {
		t.Fatalf("expected 4000000 ugnot escrowed, got %d", TotalEscrowedUgnot())
	}
	assertSolvency(t)

	// Builder 1 submits milestone 0
	testing.SetRealm(testing.NewUserRealm(b1))
	testing.SetOriginSend(nil)
	SubmitMilestone(cross(cur), id, 0, "https://github.com/org/repo/pull/1", sampleSha)

	// Sponsor approves milestone 0
	b1Before := banker.NewReadonlyBanker().GetCoin(b1, DenomUgnot)
	testing.SetRealm(testing.NewUserRealm(sp))
	digest1 := ApproveAndPayMilestone(cross(cur), id, 0)
	if len(digest1) != 64 {
		t.Fatalf("expected 64-hex receipt digest, got %q", digest1)
	}
	b1After := banker.NewReadonlyBanker().GetCoin(b1, DenomUgnot)
	if b1After-b1Before != 1_500_000 {
		t.Fatalf("expected builder1 payout 1500000, got %d", b1After-b1Before)
	}
	if TotalEscrowedUgnot() != 2_500_000 || TotalPaidUgnot() != 1_500_000 {
		t.Fatalf("unexpected totals escrowed=%d paid=%d", TotalEscrowedUgnot(), TotalPaidUgnot())
	}
	assertSolvency(t)

	// Builder 2 submits milestone 1
	testing.SetRealm(testing.NewUserRealm(b2))
	SubmitMilestone(cross(cur), id, 1, "https://github.com/org/repo/pull/2", sampleSha2)

	b2Before := banker.NewReadonlyBanker().GetCoin(b2, DenomUgnot)
	testing.SetRealm(testing.NewUserRealm(sp))
	digest2 := ApproveAndPayMilestone(cross(cur), id, 1)
	if len(digest2) != 64 || digest1 == digest2 {
		t.Fatalf("expected distinct 64-hex digest, got %q", digest2)
	}
	if banker.NewReadonlyBanker().GetCoin(b2, DenomUgnot)-b2Before != 2_500_000 {
		t.Fatalf("builder2 payout mismatch")
	}
	if TotalEscrowedUgnot() != 0 || TotalPaidUgnot() != 4_000_000 || ReceiptCount() != 2 {
		t.Fatalf("final totals mismatch")
	}
	if mustGetBounty(id).Status != StatusCompleted {
		t.Fatalf("expected StatusCompleted, got %s", mustGetBounty(id).Status)
	}
	assertSolvency(t)
}

func TestRejectAndResubmitFlow(cur realm, t *testing.T) {
	resetStateForTest(cur)
	sp := sponsorAddr()
	b1 := builder1Addr()
	b2 := builder2Addr()

	id := fundBountyAs(cur, sp, "CLI Hardening", "Harden CLI checks.", "Patch", "1000000", 1_000_000)

	testing.SetRealm(testing.NewUserRealm(b1))
	SubmitMilestone(cross(cur), id, 0, "https://example.com/pr/1", sampleSha)

	testing.SetRealm(testing.NewUserRealm(sp))
	RejectSubmission(cross(cur), id, 0, "Missing negative tests")

	ms := mustGetBounty(id).Milestones[0]
	if ms.Status != MsOpen || ms.RejectionReason != "Missing negative tests" || ms.Builder != "" {
		t.Fatalf("reject state unexpected: %+v", ms)
	}

	testing.SetRealm(testing.NewUserRealm(b2))
	SubmitMilestone(cross(cur), id, 0, "https://example.com/pr/2", sampleSha2)

	testing.SetRealm(testing.NewUserRealm(sp))
	ApproveAndPayMilestone(cross(cur), id, 0)
	if mustGetBounty(id).Status != StatusCompleted || TotalEscrowedUgnot() != 0 {
		t.Fatalf("expected completed after resubmit")
	}
	assertSolvency(t)
}

func TestPartialRefundLeavesNoTrappedFunds(cur realm, t *testing.T) {
	resetStateForTest(cur)
	sp := sponsorAddr()
	b1 := builder1Addr()

	id := fundBountyAs(
		cur,
		sp,
		"Two Stage Audit",
		"Phase 1 and Phase 2 audit",
		"Phase 1, Phase 2",
		"1200000, 800000",
		2_000_000,
	)

	testing.SetRealm(testing.NewUserRealm(b1))
	SubmitMilestone(cross(cur), id, 0, "https://example.com/report", sampleSha)

	testing.SetRealm(testing.NewUserRealm(sp))
	ApproveAndPayMilestone(cross(cur), id, 0)

	spBefore := banker.NewReadonlyBanker().GetCoin(sp, DenomUgnot)
	refunded := RefundUnpaidMilestones(cross(cur), id)
	if refunded != 800_000 {
		t.Fatalf("expected 800000 refunded, got %d", refunded)
	}
	if banker.NewReadonlyBanker().GetCoin(sp, DenomUgnot)-spBefore != 800_000 {
		t.Fatalf("sponsor balance did not increase by refund")
	}
	if TotalEscrowedUgnot() != 0 || mustGetBounty(id).Status != StatusRefunded {
		t.Fatalf("expected 0 escrowed and StatusRefunded")
	}
	assertSolvency(t)

	assertPanics(t, func() {
		RefundUnpaidMilestones(cross(cur), id)
	})
}

func TestRefundCannotStealInReviewMilestone(cur realm, t *testing.T) {
	resetStateForTest(cur)
	sp := sponsorAddr()
	b1 := builder1Addr()

	id := fundBountyAs(
		cur,
		sp,
		"Protected Review",
		"Ensure in-review milestone cannot be refunded away",
		"M0, M1",
		"1000000, 500000",
		1_500_000,
	)

	testing.SetRealm(testing.NewUserRealm(b1))
	SubmitMilestone(cross(cur), id, 0, "https://example.com/pr", sampleSha)

	testing.SetRealm(testing.NewUserRealm(sp))
	refunded := RefundUnpaidMilestones(cross(cur), id)
	if refunded != 500_000 || TotalEscrowedUgnot() != 1_000_000 {
		t.Fatalf("expected only M1 refunded and 1000000 retained for M0")
	}
	if mustGetBounty(id).Status != StatusInReview {
		t.Fatalf("expected StatusInReview to remain")
	}
	ApproveAndPayMilestone(cross(cur), id, 0)
	if TotalEscrowedUgnot() != 0 {
		t.Fatalf("expected 0 escrowed after paying M0")
	}
	assertSolvency(t)
}

func TestAccessControlNonSponsorRejected(cur realm, t *testing.T) {
	resetStateForTest(cur)
	sp := sponsorAddr()
	b1 := builder1Addr()
	att := attackerAddr()

	id := fundBountyAs(cur, sp, "Auth Gate", "Check strict sponsor auth", "M0", "1000000", 1_000_000)

	testing.SetRealm(testing.NewUserRealm(b1))
	SubmitMilestone(cross(cur), id, 0, "https://example.com/work", sampleSha)

	testing.SetRealm(testing.NewUserRealm(att))
	assertPanics(t, func() {
		ApproveAndPayMilestone(cross(cur), id, 0)
	})
	assertPanics(t, func() {
		RejectSubmission(cross(cur), id, 0, "hijack")
	})
	assertPanics(t, func() {
		RefundUnpaidMilestones(cross(cur), id)
	})
}

func TestSponsorCannotSelfSubmit(cur realm, t *testing.T) {
	resetStateForTest(cur)
	sp := sponsorAddr()
	id := fundBountyAs(cur, sp, "Self Guard", "No self submit", "M0", "500000", 500_000)

	testing.SetRealm(testing.NewUserRealm(sp))
	assertPanics(t, func() {
		SubmitMilestone(cross(cur), id, 0, "https://example.com/self", sampleSha)
	})
}

func TestDoubleApprovePanics(cur realm, t *testing.T) {
	resetStateForTest(cur)
	sp := sponsorAddr()
	b1 := builder1Addr()
	id := fundBountyAs(cur, sp, "No Double Pay", "Check terminal paid state", "M0", "500000", 500_000)

	testing.SetRealm(testing.NewUserRealm(b1))
	SubmitMilestone(cross(cur), id, 0, "https://example.com/pr", sampleSha)

	testing.SetRealm(testing.NewUserRealm(sp))
	ApproveAndPayMilestone(cross(cur), id, 0)

	assertPanics(t, func() {
		ApproveAndPayMilestone(cross(cur), id, 0)
	})
}

func TestCreateBountyRejectsMismatchedFundingAndBadInputs(cur realm, t *testing.T) {
	resetStateForTest(cur)
	sp := sponsorAddr()

	assertPanics(t, func() {
		fundBountyAs(cur, sp, "Underfunded", "Attach too little ugnot", "M0", "1000000", 999_999)
	})
	assertPanics(t, func() {
		fundBountyAs(cur, sp, "Overfunded", "Attach too much ugnot", "M0", "1000000", 1_000_001)
	})
	assertPanics(t, func() {
		fundBountyAs(cur, sp, "", "Empty title", "M0", "1000000", 1_000_000)
	})
	assertPanics(t, func() {
		fundBountyAs(cur, sp, "Bad CSV", "Mismatched lists", "M0, M1", "1000000", 1_000_000)
	})
	if BountyCount() != 0 || TotalEscrowedUgnot() != 0 {
		t.Fatalf("failed creates mutated state")
	}
}

func TestSubmitRejectsInvalidSha256AndOutOfBounds(cur realm, t *testing.T) {
	resetStateForTest(cur)
	sp := sponsorAddr()
	b1 := builder1Addr()
	id := fundBountyAs(cur, sp, "Validation", "Check hash + index", "M0", "500000", 500_000)

	testing.SetRealm(testing.NewUserRealm(b1))
	assertPanics(t, func() {
		SubmitMilestone(cross(cur), id, 0, "https://example.com/pr", "not-a-sha256")
	})
	assertPanics(t, func() {
		SubmitMilestone(cross(cur), id, 0, "https://example.com/pr", "zzzz"+sampleSha[4:])
	})
	assertPanics(t, func() {
		SubmitMilestone(cross(cur), id, 1, "https://example.com/pr", sampleSha)
	})
	assertPanics(t, func() {
		SubmitMilestone(cross(cur), id, -1, "https://example.com/pr", sampleSha)
	})
}

func TestNonEOACallRejectedOnCreateBounty(cur realm, t *testing.T) {
	resetStateForTest(cur)
	testing.IssueCoins(realmAddr(), chain.NewCoins(chain.NewCoin(DenomUgnot, 1_000_000)))
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/evil/proxy"))
	testing.SetOriginSend(chain.NewCoins(chain.NewCoin(DenomUgnot, 1_000_000)))

	assertPanics(t, func() {
		CreateBounty(cross(cur), "Proxy Attack", "Should reject code realm caller", "M0", "1000000")
	})
}

func TestViewsAndRenderRoutesZeroPanics(cur realm, t *testing.T) {
	resetStateForTest(cur)
	// Empty state renders cleanly
	if !strings.Contains(Render(""), "TavernEscrow") {
		t.Fatalf("empty home render missing header")
	}

	sp := sponsorAddr()
	b1 := builder1Addr()
	id := fundBountyAs(cur, sp, "Render | Pipe `Test`", "Check sanitization & links", "Step 1", "2000000", 2_000_000)

	testing.SetRealm(testing.NewUserRealm(b1))
	SubmitMilestone(cross(cur), id, 0, "https://example.com/pr/9", sampleSha)

	testing.SetRealm(testing.NewUserRealm(sp))
	digest := ApproveAndPayMilestone(cross(cur), id, 0)

	summary := GetBountySummary(1)
	if !strings.Contains(summary, "Completed") || !strings.Contains(summary, "2.000000 GNOT") {
		t.Fatalf("unexpected summary: %s", summary)
	}
	recStr := GetReceipt(1)
	if !strings.Contains(recStr, digest) {
		t.Fatalf("receipt string missing digest: %s", recStr)
	}

	home := Render("")
	if !strings.Contains(home, "Render / Pipe 'Test'") || !strings.Contains(home, ":bounty/1") {
		t.Fatalf("home render unexpected:\n%s", home)
	}
	bPage := Render("bounty/1")
	if !strings.Contains(bPage, "Receipt #1") || !strings.Contains(bPage, "Step 1") {
		t.Fatalf("bounty page unexpected:\n%s", bPage)
	}
	recs := Render("receipts")
	if !strings.Contains(recs, digest[:16]) {
		t.Fatalf("receipts page unexpected:\n%s", recs)
	}
	rec1 := Render("receipt/1")
	if !strings.Contains(rec1, digest) || !strings.Contains(rec1, sampleSha) {
		t.Fatalf("single receipt page unexpected:\n%s", rec1)
	}
	stats := Render("stats")
	if !strings.Contains(stats, b1.String()) || !strings.Contains(stats, sp.String()) {
		t.Fatalf("stats page unexpected:\n%s", stats)
	}
	unknown := Render("nonexistent/404")
	if !strings.Contains(unknown, "Unknown path") {
		t.Fatalf("unknown route unexpected:\n%s", unknown)
	}
	badID := Render("bounty/999")
	if !strings.Contains(badID, "Bounty not found") {
		t.Fatalf("missing bounty route unexpected:\n%s", badID)
	}
}

func TestMaxMilestonesBoundaryAndReceiptLookupError(cur realm, t *testing.T) {
	resetStateForTest(cur)
	sp := sponsorAddr()

	// 11 milestones exceeds MaxMilestones (10)
	assertPanics(t, func() {
		fundBountyAs(
			cur,
			sp,
			"Too Many",
			"11 milestones should fail",
			"m1,m2,m3,m4,m5,m6,m7,m8,m9,m10,m11",
			"1,1,1,1,1,1,1,1,1,1,1",
			11,
		)
	})

	// 10 milestones succeeds cleanly
	id := fundBountyAs(
		cur,
		sp,
		"Ten Milestones",
		"Exact MaxMilestones limit",
		"m1,m2,m3,m4,m5,m6,m7,m8,m9,m10",
		"100,100,100,100,100,100,100,100,100,100",
		1000,
	)
	if id != 1 || len(mustGetBounty(id).Milestones) != MaxMilestones || TotalEscrowedUgnot() != 1000 {
		t.Fatalf("expected 10 milestones and 1000 ugnot")
	}
	assertSolvency(t)

	assertLocalPanics(t, func() {
		GetReceipt(1)
	})
	assertLocalPanics(t, func() {
		GetBountySummary(99)
	})
}

func TestRejectSubmissionEmptyReasonPanicsAndReservesState(cur realm, t *testing.T) {
	resetStateForTest(cur)
	sp := sponsorAddr()
	b1 := builder1Addr()

	id := fundBountyAs(cur, sp, "Reject Reason Check", "Empty reason rejected", "M0", "500000", 500_000)

	testing.SetRealm(testing.NewUserRealm(b1))
	SubmitMilestone(cross(cur), id, 0, "https://example.com/pr/1", sampleSha)

	testing.SetRealm(testing.NewUserRealm(sp))
	assertPanics(t, func() {
		RejectSubmission(cross(cur), id, 0, "   ")
	})
	if mustGetBounty(id).Milestones[0].Status != MsInReview {
		t.Fatalf("milestone should remain InReview after rejected RejectSubmission")
	}
}
