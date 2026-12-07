package escrow

import (
	"crypto/sha256"
	"encoding/hex"
	"math"
	"strconv"
	"strings"
)

const (
	DenomUgnot           = "ugnot"
	MaxMilestones        = 10
	MaxMilestoneUgnot    = int64(1_000_000_000_000_000)
	MaxMilestoneTitleLen = 80
	MaxReasonLen         = 300
)

type BountyStatus string

const (
	StatusOpen      BountyStatus = "Open"
	StatusInReview  BountyStatus = "InReview"
	StatusCompleted BountyStatus = "Completed"
	StatusRefunded  BountyStatus = "Refunded"
	StatusDisputed  BountyStatus = "Disputed"
)

type MilestoneStatus string

const (
	MsOpen     MilestoneStatus = "Open"
	MsInReview MilestoneStatus = "InReview"
	MsPaid     MilestoneStatus = "Paid"
	MsRefunded MilestoneStatus = "Refunded"
)

type Milestone struct {
	Index           int
	Title           string
	AmountUgnot     int64
	Status          MilestoneStatus
	Builder         address
	ArtifactURI     string
	ArtifactSha256  string
	RejectionReason string
	ReceiptID       uint64
}

type Bounty struct {
	ID            uint64
	Sponsor       address
	Title         string
	Summary       string
	TotalUgnot    int64
	PaidUgnot     int64
	RefundedUgnot int64
	Status        BountyStatus
	CreatedHeight int64
	Milestones    []Milestone
}

type AuditReceipt struct {
	ID             uint64
	BountyID       uint64
	MilestoneIndex int
	Sponsor        address
	Builder        address
	AmountUgnot    int64
	ArtifactURI    string
	ArtifactSha256 string
	BlockHeight    int64
	ReceiptDigest  string
}

func isValidSha256Hex(s string) bool {
	if len(s) != 64 {
		return false
	}
	for i := 0; i < len(s); i++ {
		c := s[i]
		isDigit := c >= '0' && c <= '9'
		isLower := c >= 'a' && c <= 'f'
		isUpper := c >= 'A' && c <= 'F'
		if !isDigit && !isLower && !isUpper {
			return false
		}
	}
	return true
}

func parseMilestonesCSV(titlesCSV, amountsCSV string) ([]Milestone, int64) {
	rawTitles := strings.Split(titlesCSV, ",")
	rawAmounts := strings.Split(amountsCSV, ",")
	if len(rawTitles) == 0 || len(rawTitles) != len(rawAmounts) {
		panic("milestone titles and amounts must be non-empty and equal length")
	}
	if len(rawTitles) > MaxMilestones {
		panic("too many milestones (max 10)")
	}

	milestones := make([]Milestone, len(rawTitles))
	var sum int64
	for i := range rawTitles {
		title := strings.TrimSpace(rawTitles[i])
		amtStr := strings.TrimSpace(rawAmounts[i])
		if title == "" || len(title) > MaxMilestoneTitleLen {
			panic("milestone title must be 1.." + strconv.Itoa(MaxMilestoneTitleLen) + " chars")
		}
		amt, err := strconv.ParseInt(amtStr, 10, 64)
		if err != nil || amt <= 0 || amt > MaxMilestoneUgnot {
			panic("milestone amount must be positive integer ugnot within bound")
		}
		if sum > math.MaxInt64-amt {
			panic("milestone sum overflows int64")
		}
		milestones[i] = Milestone{
			Index:       i,
			Title:       title,
			AmountUgnot: amt,
			Status:      MsOpen,
		}
		sum += amt
	}
	return milestones, sum
}

func computeReceiptDigest(
	receiptID uint64,
	bountyID uint64,
	milestoneIdx int,
	builder address,
	amountUgnot int64,
	artifactSha256 string,
	blockHeight int64,
) string {
	payload := strings.Join([]string{
		strconv.FormatUint(receiptID, 10),
		strconv.FormatUint(bountyID, 10),
		strconv.Itoa(milestoneIdx),
		builder.String(),
		strconv.FormatInt(amountUgnot, 10),
		strings.ToLower(artifactSha256),
		strconv.FormatInt(blockHeight, 10),
	}, "|")
	sum := sha256.Sum256([]byte(payload))
	return hex.EncodeToString(sum[:])
}

func formatGnot(ugnot int64) string {
	whole := ugnot / 1_000_000
	frac := ugnot % 1_000_000
	if frac < 0 {
		frac = -frac
	}
	fracStr := strconv.FormatInt(frac, 10)
	for len(fracStr) < 6 {
		fracStr = "0" + fracStr
	}
	return strconv.FormatInt(whole, 10) + "." + fracStr + " GNOT"
}
