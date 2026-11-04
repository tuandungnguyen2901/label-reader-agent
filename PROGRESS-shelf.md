# Label Reader — Shelf workstream progress

Branch `feature/shelf`. Spec: PROMPT.md ("My Shelf"). Simulator: `iPhone 16 shelf` only. One task per run.
Compare from Shelf belongs to the "final" stream, so it isn't tracked here.

## Tasks
- [ ] S1. SwiftData `SavedScan` (label text, result JSON, date, editable name, pinned) + `ShelfStore`; auto-save every result; unit tests
- [ ] S2. Shelf tab: newest first (pinned staples on top), search by name or ingredient, pin, swipe to delete, rename; open a saved item offline with "Scanned <date>"; older than 30 days → "Rescan to check the recipe"; "Delete all" (Settings section); unit tests for search/sort/age
- [ ] S3. `ScanDiff` ("What changed": allergen + flag changes first, then added/removed ingredients, e.g. "New: sesame flour"), deterministic + unit tests; "Rescan" on a saved item updates that same item and shows the diff
- [ ] S4. Avoid-list re-check: when "I'm avoiding..." changes, match saved items' stored allergens locally (AvoidMatcher) and show which now match; unit tests
- [ ] S5. Shelf UI test: paste a label → result → item appears on Shelf → reopen it offline

## Log

## Decisions

## Blocked: needs human
- None.
