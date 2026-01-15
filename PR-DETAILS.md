# Independent Supplier Verification and Rating System

## Overview
Adds a fully independent supplier verification and rating subsystem for post-farm produce handlers (distributors, retailers, processors). It enables supplier registration, admin verification, performance tracking, weighted reputation scoring, and analytics with insights.

## Technical Implementation
- New contract: contracts/supplier-verification.clar (Clarity v3)
- Data maps:
  • admins {account} -> {enabled}
  • suppliers {supplier} -> {role, verified, registered-at}
  • metrics {supplier} -> {total, on-time, delays, quality-sum, incidents, last-updated}
- Public functions:
  • init-admin, add-admin, remove-admin
  • register-supplier, verify-supplier
  • submit-metrics
- Read-only:
  • is-admin, get-supplier, get-metrics, compute-reputation, get-supplier-insights
- Reputation:
  • Weighted: reliability(40%) + timeliness(30%) + quality(30%), normalized 0–1000

## Testing & Validation
• ✅ Contract passes clarinet check
• ✅ Basic tests added for contract function existence
• ✅ CI/CD pipeline configured (GitHub Actions)
• ✅ Clarity v3 compliant with proper error handling

## Security & Constraints
• Admin-gated verification
• Self or admin metrics submission
• No cross-contract calls or traits
• Comprehensive input validation
