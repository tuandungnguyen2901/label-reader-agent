# Mission
Several agents are improving Label Reader (SwiftUI iOS 17+ app in this folder, backend in backend/) in
parallel, each in its own files. One of them just finished. Your job: build, run every test, and fix what
the finished work broke, until everything is green. Run details (area that finished, areas still running,
simulator id, marker file names) are at the end of this prompt.

# Every run, do this in order
1. Read TEST_PROGRESS.md if it exists (create it on the first run). It holds what earlier runs found.
2. Build and run the tests, all in the background-free terminal (no Simulator.app):
   - `cd backend && npm run typecheck && npm test`
   - `xcodebuild test -project LabelReader.xcodeproj -scheme LabelReader -destination 'id=$SIM_ID'
      -derivedDataPath /private/tmp/claude-501/lr-loop-dd -resultBundlePath /private/tmp/claude-501/lr-loop-<n>.xcresult`
     (unit tests and UI tests). Use `xcrun xcresulttool` to read failures.
3. Classify each failure by the file that has to change:
   - In a FINISHED area (or shared code the finished area clearly broke, e.g. a test that still expects an old
     identifier the finished area renamed): fix it. Prefer fixing the test when the new behaviour is intended
     (check the area's purpose below); fix the code when it's a real bug.
   - In a STILL-RUNNING area: don't edit it. Write it down in TEST_PROGRESS.md as "waiting on <area>".
   - Flaky (passes on a re-run of just that test): note it, don't chase it.
4. Re-run the failing tests after each fix, then the whole suite once more.
5. Update TEST_PROGRESS.md: counts (unit, UI, backend), what you fixed (file + one line why), what's left.
6. Stop conditions:
   - Everything passes: create the green marker file with a 3-line summary (counts + fixes). Stop.
   - Only "waiting on <running area>" or flaky failures remain: create the blocked marker file listing them. Stop.
   - Otherwise stop and let the next run continue.

# Areas (who owns which files)
- scan: Features/Scan/* (camera-first scan, multiple photos, avoid chips, staged loading)
- result: Features/Result/* (verdict first, grouping, avoid banner, sample-answer banner, action bar)
- tabs: Features/Shelf/*, Features/Purchased/*, Features/Compare/* (empty states, rows, filters, today at a glance)
- onboarding: Features/Onboarding/*, Features/Settings/*, small hook in App/RootView.swift / App/LabelReaderApp.swift
- ocr: Services/OCRTextCleaner.swift, Services/TextRecognizer.swift, Features/Scan/ScanTextMerger.swift
  (keep only ingredients, allergen lines and nutrition numbers; drop marketing/company text; best copy of duplicates)
- naming: Models/SavedScan.swift, Models/LabelAnalysis.swift (productName), Services/ShelfStore.swift,
  Services/ProductNameReader.swift, Services/ClaudeProxyExplainer.swift, Services/LabelExplainer.swift,
  Services/MockExplainer.swift, backend/*, product-name parts of Features/Scan/ScanViewModel.swift
  (every scan gets a product title, never the verdict headline or the scan text)
- plain: IngredientCard in Features/Result/ResultView.swift, Features/Result/ReadAloud.swift, Services/SimpleTerms.swift,
  Models/LabelAnalysis.swift (Ingredient.plain, plainLine), backend plain field (prompt p6, schema, sanitize, store)
  (one plain line per card, "More" opens the details)
- wrap: Models/TextWrap.swift and its callers outside IngredientCard (text should wrap naturally, no orphan words)
- shared (anyone may need a fix here, only when the cause is a finished area): Models/*, Services/*, Tests/*

# Rules
- Never commit, push, or switch branches. Never run `git checkout -- <file>`, `git stash`, or `git reset`.
- Never delete or modify simulator runtimes (`xcrun simctl runtime ...`), and never delete simulator devices:
  leave all devices alone. Don't open Simulator.app.
- Never read or print backend/.dev.vars. Don't call Gemini or any LLM API. Don't run wrangler deploy/login.
- Keep accessibility identifiers, VoiceOver labels and Dynamic Type behaviour intact when fixing.
- Small, targeted fixes only; don't redesign features.
