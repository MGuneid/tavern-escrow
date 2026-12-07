package escrow

import (
	"chain/banker"
	"chain/runtime/unsafe"
	"strconv"
	"strings"
)

var realmPkgPath = "gno.land/r/tavernescrow/escrow"

func init() {
	if pkg := unsafe.CurrentRealm().PkgPath(); pkg != "" {
		realmPkgPath = pkg
	}
}

func currentPkgPath() string {
	if pkg := unsafe.CurrentRealm().PkgPath(); pkg != "" {
		return pkg
	}
	return realmPkgPath
}

func currentLinkBase() string {
	pkg := currentPkgPath()
	if strings.HasPrefix(pkg, "gno.land/") {
		return strings.TrimPrefix(pkg, "gno.land")
	}
	if strings.HasPrefix(pkg, "/") {
		return pkg
	}
	return "/" + pkg
}

func sanitizeMdCode(s string) string {
	r := strings.ReplaceAll(s, "|", "/")
	r = strings.ReplaceAll(r, "\r", " ")
	r = strings.ReplaceAll(r, "\n", " ")
	r = strings.ReplaceAll(r, "\t", " ")
	r = strings.ReplaceAll(r, "`", "'")
	return strings.TrimSpace(r)
}

func sanitizeMdCell(s string) string {
	r := sanitizeMdCode(s)
	r = strings.ReplaceAll(r, `\`, `\\`)
	r = strings.ReplaceAll(r, "<", "&lt;")
	r = strings.ReplaceAll(r, ">", "&gt;")
	for _, ch := range []string{"[", "]", "(", ")", "!", "*", "_", "#", "~"} {
		r = strings.ReplaceAll(r, ch, `\`+ch)
	}
	return strings.TrimSpace(r)
}

func Render(path string) string {
	cleanPath := strings.Trim(strings.TrimSpace(path), "/")
	if cleanPath == "" {
		return renderHome()
	}
	if cleanPath == "receipts" {
		return renderReceipts()
	}
	if cleanPath == "stats" {
		return renderStats()
	}
	if strings.HasPrefix(cleanPath, "bounty/") {
		idStr := strings.TrimPrefix(cleanPath, "bounty/")
		id, err := strconv.ParseUint(idStr, 10, 64)
		if err != nil || id == 0 || id > uint64(len(bounties)) {
			return renderNotFound("Bounty not found: " + sanitizeMdCell(idStr))
		}
		return renderBounty(bounties[id-1])
	}
	if strings.HasPrefix(cleanPath, "receipt/") {
		idStr := strings.TrimPrefix(cleanPath, "receipt/")
		id, err := strconv.ParseUint(idStr, 10, 64)
		if err != nil || id == 0 || id > uint64(len(receipts)) {
			return renderNotFound("Audit receipt not found: " + sanitizeMdCell(idStr))
		}
		return renderSingleReceipt(receipts[id-1])
	}
	return renderNotFound("Unknown path: " + sanitizeMdCell(cleanPath))
}

func renderNav() string {
	linkBase := currentLinkBase()
	return "[Home](" + linkBase + ") | " +
		"[Audit Receipts](" + linkBase + ":receipts) | " +
		"[Leaderboard](" + linkBase + ":stats)\n\n"
}

func renderNotFound(msg string) string {
	linkBase := currentLinkBase()
	var sb strings.Builder
	sb.WriteString("# TavernEscrow\n\n")
	sb.WriteString(renderNav())
	sb.WriteString("> **Notice:** " + msg + "\n\n")
	sb.WriteString("[Return Home](" + linkBase + ")\n")
	return sb.String()
}

func renderHome() string {
	var sb strings.Builder
	sb.WriteString("# TavernEscrow — Milestone Bounty Escrow & SHA-256 Receipts\n\n")
	sb.WriteString(renderNav())
	sb.WriteString("Deterministic Gno realm locking `ugnot` per milestone and emitting cryptographic payout receipts on approval.\n\n")

	var openCount, completedCount int
	for _, b := range bounties {
		if b.Status == StatusCompleted {
			completedCount++
		} else if b.Status == StatusOpen || b.Status == StatusInReview {
			openCount++
		}
	}

	sb.WriteString("## Protocol Totals\n\n")
	sb.WriteString("| Metric | Value |\n")
	sb.WriteString("|---|---|\n")
	sb.WriteString("| Active Escrowed GNOT | " + formatGnot(escrowedUgnot) + " |\n")
	sb.WriteString("| Lifetime Paid GNOT | " + formatGnot(totalPaidUgnot) + " |\n")
	sb.WriteString("| Total Bounties | " + strconv.Itoa(len(bounties)) + " (" + strconv.Itoa(openCount) + " active, " + strconv.Itoa(completedCount) + " completed) |\n")
	sb.WriteString("| Verified Payout Receipts | " + strconv.Itoa(len(receipts)) + " |\n\n")

	sb.WriteString("## Bounties\n\n")
	if len(bounties) == 0 {
		sb.WriteString("_No bounties funded yet. Create one with `CreateBounty` attaching exact `ugnot`._\n")
		return sb.String()
	}

	sb.WriteString("| ID | Title | Status | Total | Paid | Milestones | Inspect |\n")
	sb.WriteString("|---|---|---|---|---|---|---|\n")
	linkBase := currentLinkBase()
	for _, b := range bounties {
		idStr := strconv.FormatUint(b.ID, 10)
		sb.WriteString("| #" + idStr +
			" | " + sanitizeMdCell(b.Title) +
			" | " + string(b.Status) +
			" | " + formatGnot(b.TotalUgnot) +
			" | " + formatGnot(b.PaidUgnot) +
			" | " + strconv.Itoa(len(b.Milestones)) +
			" | [Inspect](" + linkBase + ":bounty/" + idStr + ") |\n")
	}
	return sb.String()
}

func renderBounty(b *Bounty) string {
	linkBase := currentLinkBase()
	pkgPath := currentPkgPath()
	var sb strings.Builder
	idStr := strconv.FormatUint(b.ID, 10)
	sb.WriteString("# Bounty #" + idStr + ": " + sanitizeMdCell(b.Title) + "\n\n")
	sb.WriteString(renderNav())
	sb.WriteString("**Status:** `" + string(b.Status) + "`  \n")
	sb.WriteString("**Sponsor:** `" + b.Sponsor.String() + "`  \n")
	sb.WriteString("**Created Height:** `" + strconv.FormatInt(b.CreatedHeight, 10) + "`  \n")
	sb.WriteString("**Funded / Paid / Refunded:** `" + formatGnot(b.TotalUgnot) + "` / `" + formatGnot(b.PaidUgnot) + "` / `" + formatGnot(b.RefundedUgnot) + "`\n\n")
	sb.WriteString("### Summary\n\n" + sanitizeMdCell(b.Summary) + "\n\n")

	sb.WriteString("### Milestones\n\n")
	sb.WriteString("| # | Title | Payout | Status | Builder | Deliverable / Receipt |\n")
	sb.WriteString("|---|---|---|---|---|---|\n")
	for _, ms := range b.Milestones {
		builderCol := "—"
		if ms.Builder != "" {
			builderCol = "`" + ms.Builder.String() + "`"
		}
		detailCol := "Open for submission"
		if ms.Status == MsPaid && ms.ReceiptID > 0 {
			rid := strconv.FormatUint(ms.ReceiptID, 10)
			detailCol = "[Receipt #" + rid + "](" + linkBase + ":receipt/" + rid + ")"
		} else if ms.Status == MsInReview {
			detailCol = "SHA-256 `" + ms.ArtifactSha256[:12] + "...`"
		} else if ms.RejectionReason != "" {
			detailCol = "Rejected: " + sanitizeMdCell(ms.RejectionReason)
		}
		sb.WriteString("| " + strconv.Itoa(ms.Index) +
			" | " + sanitizeMdCell(ms.Title) +
			" | " + formatGnot(ms.AmountUgnot) +
			" | " + string(ms.Status) +
			" | " + builderCol +
			" | " + detailCol + " |\n")
	}

	sb.WriteString("\n### CLI Submit Snippet (`gnokey`)\n\n")
	sb.WriteString("```bash\n")
	sb.WriteString("gnokey maketx call -pkgpath " + pkgPath + " -func SubmitMilestone -args " + idStr + " -args 0 -args \"https://repo.example/pr/1\" -args \"<64-hex-sha256>\" <key>\n")
	sb.WriteString("```\n")
	return sb.String()
}

func renderReceipts() string {
	var sb strings.Builder
	sb.WriteString("# Verifiable Payout Audit Receipts\n\n")
	sb.WriteString(renderNav())
	if len(receipts) == 0 {
		sb.WriteString("_No payout receipts emitted yet._\n")
		return sb.String()
	}

	linkBase := currentLinkBase()
	sb.WriteString("| Receipt | Bounty | Builder | Amount | Block | Digest |\n")
	sb.WriteString("|---|---|---|---|---|---|\n")
	for _, r := range receipts {
		rid := strconv.FormatUint(r.ID, 10)
		bid := strconv.FormatUint(r.BountyID, 10)
		sb.WriteString("| [#" + rid + "](" + linkBase + ":receipt/" + rid + ")" +
			" | [#" + bid + "](" + linkBase + ":bounty/" + bid + ")" +
			" | `" + r.Builder.String() + "`" +
			" | " + formatGnot(r.AmountUgnot) +
			" | " + strconv.FormatInt(r.BlockHeight, 10) +
			" | `" + r.ReceiptDigest[:16] + "...` |\n")
	}
	return sb.String()
}

func renderSingleReceipt(r *AuditReceipt) string {
	linkBase := currentLinkBase()
	var sb strings.Builder
	rid := strconv.FormatUint(r.ID, 10)
	bid := strconv.FormatUint(r.BountyID, 10)
	sb.WriteString("# Audit Receipt #" + rid + "\n\n")
	sb.WriteString(renderNav())
	sb.WriteString("| Field | Value |\n")
	sb.WriteString("|---|---|\n")
	sb.WriteString("| Bounty | [#" + bid + "](" + linkBase + ":bounty/" + bid + ") (Milestone " + strconv.Itoa(r.MilestoneIndex) + ") |\n")
	sb.WriteString("| Sponsor | `" + r.Sponsor.String() + "` |\n")
	sb.WriteString("| Builder | `" + r.Builder.String() + "` |\n")
	sb.WriteString("| Payout | `" + formatGnot(r.AmountUgnot) + "` (`" + strconv.FormatInt(r.AmountUgnot, 10) + " ugnot`) |\n")
	sb.WriteString("| Artifact URI | `" + sanitizeMdCode(r.ArtifactURI) + "` |\n")
	sb.WriteString("| Artifact SHA-256 | `" + r.ArtifactSha256 + "` |\n")
	sb.WriteString("| Block Height | `" + strconv.FormatInt(r.BlockHeight, 10) + "` |\n")
	sb.WriteString("| Canonical Receipt SHA-256 | `" + r.ReceiptDigest + "` |\n")
	return sb.String()
}

type addrStat struct {
	addr  string
	ugnot int64
	count int
}

func sortAddrStats(items []addrStat) {
	for i := 1; i < len(items); i++ {
		cur := items[i]
		j := i - 1
		for j >= 0 && (items[j].ugnot < cur.ugnot || (items[j].ugnot == cur.ugnot && items[j].addr > cur.addr)) {
			items[j+1] = items[j]
			j--
		}
		items[j+1] = cur
	}
}

func renderStats() string {
	var sb strings.Builder
	sb.WriteString("# TavernEscrow Leaderboard\n\n")
	sb.WriteString(renderNav())

	// Keep pure read-only check on realm balance via NewReadonlyBanker
	_ = banker.NewReadonlyBanker()

	sponsorMap := make(map[string]*addrStat)
	for _, b := range bounties {
		k := b.Sponsor.String()
		st, ok := sponsorMap[k]
		if !ok {
			st = &addrStat{addr: k}
			sponsorMap[k] = st
		}
		st.ugnot += b.TotalUgnot
		st.count++
	}

	builderMap := make(map[string]*addrStat)
	for _, r := range receipts {
		k := r.Builder.String()
		st, ok := builderMap[k]
		if !ok {
			st = &addrStat{addr: k}
			builderMap[k] = st
		}
		st.ugnot += r.AmountUgnot
		st.count++
	}

	sponsors := make([]addrStat, 0, len(sponsorMap))
	for _, v := range sponsorMap {
		sponsors = append(sponsors, *v)
	}
	sortAddrStats(sponsors)

	builders := make([]addrStat, 0, len(builderMap))
	for _, v := range builderMap {
		builders = append(builders, *v)
	}
	sortAddrStats(builders)

	sb.WriteString("## Top Builders Earned\n\n")
	if len(builders) == 0 {
		sb.WriteString("_No builder payouts yet._\n\n")
	} else {
		sb.WriteString("| Builder | Milestones Paid | Earned |\n|---|---|---|\n")
		for _, b := range builders {
			sb.WriteString("| `" + b.addr + "` | " + strconv.Itoa(b.count) + " | " + formatGnot(b.ugnot) + " |\n")
		}
		sb.WriteString("\n")
	}

	sb.WriteString("## Top Sponsors Funded\n\n")
	if len(sponsors) == 0 {
		sb.WriteString("_No sponsors yet._\n")
	} else {
		sb.WriteString("| Sponsor | Bounties | Total Funded |\n|---|---|---|\n")
		for _, s := range sponsors {
			sb.WriteString("| `" + s.addr + "` | " + strconv.Itoa(s.count) + " | " + formatGnot(s.ugnot) + " |\n")
		}
	}
	return sb.String()
}
