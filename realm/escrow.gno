package escrow

import (
	"chain"
	"chain/banker"
	"chain/runtime"
	"chain/runtime/unsafe"
	"math"
	"strconv"
	"strings"
)

var (
	nextBountyID  uint64 = 1
	nextReceiptID uint64 = 1

	bounties       []*Bounty
	receipts       []*AuditReceipt
	escrowedUgnot  int64
	totalPaidUgnot int64
)

func mustGetBounty(bountyID uint64) *Bounty {
	if bountyID == 0 || bountyID > uint64(len(bounties)) {
		panic("bounty not found: " + strconv.FormatUint(bountyID, 10))
	}
	return bounties[bountyID-1]
}

func refreshBountyStatus(b *Bounty) {
	var hasOpen, hasInReview, hasRefunded bool
	for i := range b.Milestones {
		switch b.Milestones[i].Status {
		case MsOpen:
			hasOpen = true
		case MsInReview:
			hasInReview = true
		case MsRefunded:
			hasRefunded = true
		}
	}
	if hasInReview {
		b.Status = StatusInReview
	} else if hasOpen {
		b.Status = StatusOpen
	} else if hasRefunded {
		b.Status = StatusRefunded
	} else {
		b.Status = StatusCompleted
	}
}

// CreateBounty locks attached ugnot into the realm escrow and splits it into named milestones.
func CreateBounty(
	cur realm,
	title string,
	summary string,
	milestoneTitlesCSV string,
	milestoneAmountsCSV string,
) uint64 {
	if !cur.Previous().IsUserCall() {
		panic("direct EOA call required to fund bounty escrow")
	}
	cleanTitle := strings.TrimSpace(title)
	if cleanTitle == "" || len(cleanTitle) > 120 {
		panic("bounty title must be 1..120 chars")
	}
	cleanSummary := strings.TrimSpace(summary)
	if cleanSummary == "" || len(cleanSummary) > 600 {
		panic("bounty summary must be 1..600 chars")
	}

	milestones, sumUgnot := parseMilestonesCSV(milestoneTitlesCSV, milestoneAmountsCSV)
	sentCoins := unsafe.OriginSend()
	sentUgnot := sentCoins.AmountOf(DenomUgnot)
	if len(sentCoins) != 1 || sentCoins[0].Denom != DenomUgnot || sentUgnot <= 0 || sentUgnot != sumUgnot {
		panic("attached ugnot must exactly equal sum of milestone amounts")
	}
	if escrowedUgnot > math.MaxInt64-sumUgnot {
		panic("global escrow limit exceeded")
	}

	// Verify actual realm bank balance covers prior escrowed funds plus this deposit.
	held := banker.NewReadonlyBanker().GetCoin(cur.Address(), DenomUgnot)
	if held < escrowedUgnot+sentUgnot {
		panic("insufficient realm ugnot custody for attached escrow")
	}

	id := nextBountyID
	nextBountyID++

	b := &Bounty{
		ID:            id,
		Sponsor:       cur.Previous().Address(),
		Title:         cleanTitle,
		Summary:       cleanSummary,
		TotalUgnot:    sumUgnot,
		PaidUgnot:     0,
		RefundedUgnot: 0,
		Status:        StatusOpen,
		CreatedHeight: runtime.ChainHeight(),
		Milestones:    milestones,
	}
	bounties = append(bounties, b)
	escrowedUgnot += sumUgnot

	chain.Emit(
		"BountyCreated",
		"bounty_id", strconv.FormatUint(id, 10),
		"sponsor", b.Sponsor.String(),
		"total_ugnot", strconv.FormatInt(sumUgnot, 10),
	)
	return id
}

// SubmitMilestone lets a builder attach a deliverable URI and 64-hex SHA-256 digest to an open milestone.
func SubmitMilestone(cur realm, bountyID uint64, milestoneIdx int, artifactURI string, artifactSha256 string) {
	b := mustGetBounty(bountyID)
	if milestoneIdx < 0 || milestoneIdx >= len(b.Milestones) {
		panic("milestone index out of bounds")
	}
	caller := cur.Previous().Address()
	if caller == b.Sponsor {
		panic("sponsor cannot submit own milestone")
	}
	ms := &b.Milestones[milestoneIdx]
	if ms.Status != MsOpen {
		panic("milestone is not open for submission")
	}
	uri := strings.TrimSpace(artifactURI)
	if uri == "" || len(uri) > 300 {
		panic("artifact URI must be 1..300 chars")
	}
	digest := strings.ToLower(strings.TrimSpace(artifactSha256))
	if !isValidSha256Hex(digest) {
		panic("artifactSha256 must be a valid 64-char hex SHA-256 digest")
	}

	ms.Status = MsInReview
	ms.Builder = caller
	ms.ArtifactURI = uri
	ms.ArtifactSha256 = digest
	ms.RejectionReason = ""
	refreshBountyStatus(b)

	chain.Emit(
		"MilestoneSubmitted",
		"bounty_id", strconv.FormatUint(bountyID, 10),
		"milestone_idx", strconv.Itoa(milestoneIdx),
		"builder", caller.String(),
		"artifact_sha256", digest,
	)
}

// ApproveAndPayMilestone releases the milestone's escrowed ugnot to the builder and emits an AuditReceipt.
func ApproveAndPayMilestone(cur realm, bountyID uint64, milestoneIdx int) string {
	b := mustGetBounty(bountyID)
	if cur.Previous().Address() != b.Sponsor {
		panic("only bounty sponsor can approve milestone")
	}
	if milestoneIdx < 0 || milestoneIdx >= len(b.Milestones) {
		panic("milestone index out of bounds")
	}
	ms := &b.Milestones[milestoneIdx]
	if ms.Status != MsInReview {
		panic("milestone must be InReview to approve")
	}
	if ms.AmountUgnot <= 0 || escrowedUgnot < ms.AmountUgnot || ms.AmountUgnot > b.TotalUgnot-b.PaidUgnot-b.RefundedUgnot {
		panic("escrow accounting invariant violated")
	}
	if totalPaidUgnot > math.MaxInt64-ms.AmountUgnot {
		panic("lifetime payout limit exceeded")
	}

	receiptID := nextReceiptID
	nextReceiptID++
	height := runtime.ChainHeight()
	digest := computeReceiptDigest(
		receiptID,
		bountyID,
		milestoneIdx,
		ms.Builder,
		ms.AmountUgnot,
		ms.ArtifactSha256,
		height,
	)

	// Effects before banker transfer.
	ms.Status = MsPaid
	ms.ReceiptID = receiptID
	b.PaidUgnot += ms.AmountUgnot
	escrowedUgnot -= ms.AmountUgnot
	totalPaidUgnot += ms.AmountUgnot
	refreshBountyStatus(b)

	receipt := &AuditReceipt{
		ID:             receiptID,
		BountyID:       bountyID,
		MilestoneIndex: milestoneIdx,
		Sponsor:        b.Sponsor,
		Builder:        ms.Builder,
		AmountUgnot:    ms.AmountUgnot,
		ArtifactURI:    ms.ArtifactURI,
		ArtifactSha256: ms.ArtifactSha256,
		BlockHeight:    height,
		ReceiptDigest:  digest,
	}
	receipts = append(receipts, receipt)

	realmBanker := banker.NewBanker(banker.BankerTypeRealmSend, cur)
	realmBanker.SendCoins(cur.Address(), ms.Builder, chain.NewCoins(chain.NewCoin(DenomUgnot, ms.AmountUgnot)))

	chain.Emit(
		"MilestonePaid",
		"receipt_id", strconv.FormatUint(receiptID, 10),
		"bounty_id", strconv.FormatUint(bountyID, 10),
		"builder", ms.Builder.String(),
		"amount_ugnot", strconv.FormatInt(ms.AmountUgnot, 10),
		"receipt_digest", digest,
	)
	return digest
}

// RejectSubmission returns an InReview milestone to Open status with a sponsor explanation.
func RejectSubmission(cur realm, bountyID uint64, milestoneIdx int, reason string) {
	b := mustGetBounty(bountyID)
	if cur.Previous().Address() != b.Sponsor {
		panic("only bounty sponsor can reject submission")
	}
	if milestoneIdx < 0 || milestoneIdx >= len(b.Milestones) {
		panic("milestone index out of bounds")
	}
	ms := &b.Milestones[milestoneIdx]
	if ms.Status != MsInReview {
		panic("milestone is not InReview")
	}
	cleanReason := strings.TrimSpace(reason)
	if cleanReason == "" || len(cleanReason) > MaxReasonLen {
		panic("rejection reason must be 1.." + strconv.Itoa(MaxReasonLen) + " chars")
	}

	ms.Status = MsOpen
	ms.Builder = ""
	ms.ArtifactURI = ""
	ms.ArtifactSha256 = ""
	ms.RejectionReason = cleanReason
	refreshBountyStatus(b)

	chain.Emit(
		"MilestoneRejected",
		"bounty_id", strconv.FormatUint(bountyID, 10),
		"milestone_idx", strconv.Itoa(milestoneIdx),
		"reason", cleanReason,
	)
}

// RefundUnpaidMilestones returns Open milestone funds to the sponsor without touching Paid or InReview milestones.
func RefundUnpaidMilestones(cur realm, bountyID uint64) int64 {
	b := mustGetBounty(bountyID)
	if cur.Previous().Address() != b.Sponsor {
		panic("only bounty sponsor can refund unpaid milestones")
	}
	if b.Status == StatusCompleted || b.Status == StatusRefunded {
		panic("bounty already finalized")
	}

	var refundAmt int64
	for i := range b.Milestones {
		if b.Milestones[i].Status == MsOpen {
			b.Milestones[i].Status = MsRefunded
			refundAmt += b.Milestones[i].AmountUgnot
		}
	}
	if refundAmt <= 0 {
		panic("no open unpaid milestones available to refund")
	}
	if escrowedUgnot < refundAmt || refundAmt > b.TotalUgnot-b.PaidUgnot-b.RefundedUgnot {
		panic("escrow accounting invariant violated")
	}

	b.RefundedUgnot += refundAmt
	escrowedUgnot -= refundAmt
	refreshBountyStatus(b)

	realmBanker := banker.NewBanker(banker.BankerTypeRealmSend, cur)
	realmBanker.SendCoins(cur.Address(), b.Sponsor, chain.NewCoins(chain.NewCoin(DenomUgnot, refundAmt)))

	chain.Emit(
		"BountyRefunded",
		"bounty_id", strconv.FormatUint(bountyID, 10),
		"sponsor", b.Sponsor.String(),
		"refunded_ugnot", strconv.FormatInt(refundAmt, 10),
	)
	return refundAmt
}

// Read-only view helpers

func BountyCount() int {
	return len(bounties)
}

func ReceiptCount() int {
	return len(receipts)
}

func TotalEscrowedUgnot() int64 {
	return escrowedUgnot
}

func TotalPaidUgnot() int64 {
	return totalPaidUgnot
}

func GetBountySummary(bountyID uint64) string {
	b := mustGetBounty(bountyID)
	return "#" + strconv.FormatUint(b.ID, 10) + " | " + b.Title + " | " + string(b.Status) +
		" | Total=" + formatGnot(b.TotalUgnot) +
		" | Paid=" + formatGnot(b.PaidUgnot) +
		" | Refunded=" + formatGnot(b.RefundedUgnot)
}

func GetReceipt(receiptID uint64) string {
	if receiptID == 0 || receiptID > uint64(len(receipts)) {
		panic("receipt not found: " + strconv.FormatUint(receiptID, 10))
	}
	r := receipts[receiptID-1]
	return "Receipt #" + strconv.FormatUint(r.ID, 10) +
		" | Bounty #" + strconv.FormatUint(r.BountyID, 10) +
		" | Builder=" + r.Builder.String() +
		" | Amount=" + formatGnot(r.AmountUgnot) +
		" | Digest=" + r.ReceiptDigest
}
