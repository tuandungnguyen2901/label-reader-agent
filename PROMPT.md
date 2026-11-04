# Mission
Build "Label Reader", a native iOS app (SwiftUI, iOS 17+) that scans a food
ingredient label and explains every ingredient in short, plain, punchy language.
Keep working until every item in the Definition of Done is true.

# Every run, do this in order
1. Read PROGRESS.md (create it on the first run with a task checklist from this spec).
   If this spec contains features or Definition of Done items that PROGRESS.md has no
   task for, add tasks for them first (the spec can grow between runs).
2. Pick the single highest-priority unfinished task. Do only that task.
3. Build and test it:
   xcodebuild -scheme LabelReader -destination 'platform=iOS Simulator,name=iPhone 16' build test
   Before marking a task done, also run the tests on the oldest supported device:
   xcodebuild -scheme LabelReader -destination 'platform=iOS Simulator,name=iPhone 11' test
   (`xcrun simctl list devices available` shows which iOS versions are installed;
   if an iOS 17 iPhone 11 simulator exists, use it via OS=17.x in the destination.)
4. If the build or tests fail, fix them before doing anything else.
5. Update PROGRESS.md: what you did, what's next, any blockers or decisions.
6. git commit with a clear message.
7. If your workstream's tasks are all met and verified, create its done file (see
   Workstreams; only "final" creates DONE) containing a short summary. Otherwise stop and let the next run continue.
Never mark a task done unless it builds, its tests pass, and you ran it in the simulator.

# Workstreams (parallel loops in git worktrees)
Several loops run at once, each in its own git worktree. A "# Workstream:" header at
the top of this prompt names yours; if there is none, you are "core".
- core (main checkout, branch agent-build, PROGRESS.md): foundation and app shell:
  services, OCR, scan/paste, result screen, photo pick, camera, settings, read aloud,
  docs/BACKEND.md, app icon + launch screen, README. Skip tasks owned by other streams,
  and leave the cross-app accessibility pass and final verification to "final".
  When your tasks are done and verified, create DONE-core (not DONE).
- compare (feature/compare): CompareEngine, Compare UI, Compare UI test.
- askai (feature/askai): AskAIPromptBuilder + AskAIConfig, "Ask more" UI.
- shelf (feature/shelf): SavedScan storage + auto-save, Shelf tab, ScanDiff
  "What changed", avoid-list re-check.
- purchased (feature/purchased, starts after shelf is merged): nutrition facts model,
  PurchaseTracker, Purchased UI, Purchased UI test.
- final (main, after everything is merged): Compare from Shelf, accessibility pass
  across every screen, then verify the whole Definition of Done; creates DONE.
Rules for feature streams (compare, askai, shelf, purchased):
- Track your work in PROGRESS-<stream>.md (create it from your stream's tasks; follow
  the same Log/Decisions/Blocked format). Never edit PROGRESS.md.
- Keep code in Features/<YourFeature>/ plus new files in Models/, Services/, Tests/.
  Touch shared files (RootView, result screen, LabelAnalysis, Settings) only with
  small additive edits (one button, one tab, one optional field) so merges stay clean.
  Don't rename, move, or refactor shared code.
- Use only the simulators named in your header, and shut them down when you finish
  testing (`xcrun simctl shutdown "<name>"`) to save memory; other loops share the Mac.
- When all your stream's tasks are done and verified, create DONE-<stream>, not DONE.

# Device support
- Deployment target: iOS 17.0 (IPHONEOS_DEPLOYMENT_TARGET = 17.0). Supports iPhone 11
  and newer. Build with the latest SDK, but any API newer than iOS 17 must be behind
  `if #available` with an iOS 17 fallback.
- Layout must work on the smallest supported screens (iPhone SE 2nd gen / iPhone 11)
  as well as Pro Max. No fixed heights that clip at large Dynamic Type sizes.
- Camera scan: check `DataScannerViewController.isSupported && .isAvailable`; if not,
  fall back to photo pick + Vision OCR (VNRecognizeTextRequest). The simulator has
  no camera, so the scan flow must degrade gracefully there too.

# Product spec
- Input: camera scan (VisionKit DataScanner or VNRecognizeTextRequest), photo
  library pick, or pasted text. Optional "I'm avoiding..." field (vegan, peanut
  allergy, low sugar).
- Output (match the web version): headline, 2-sentence summary, verdict
  (good / okay / caution), allergen chips, then a card per ingredient in label order:
    - name + short descriptor
    - What it does (max 10 words)
    - In your body (max 16 words, honest, "nothing you'll notice" is allowed)
    - Need it? Yes/No badge + max 8 words why
    - flag: ok / note / watch, with a one-line note when flagged
  Filter toggle: All / Worth knowing.

# Compare: "Which one?" (side by side)
- From a result, "Compare" lets the user scan/pick/paste a second product. Show both
  side by side (stacked on narrow screens or at large Dynamic Type sizes).
- Top of the screen is the answer, big and simple:
    "Better pick: <Product name>"  (or "About the same")
  plus up to 3 short reasons, max 8 words each, e.g.
    "No added sugar", "Fewer additives", "No peanuts (you're avoiding)".
  The user can tap either side to see its full ingredient cards.
- Under each product: verdict, allergen chips (highlight anything on the
  "I'm avoiding..." list), counts of "watch"/"note" flags and "Need it? No"
  ingredients, and ingredients only in that product.
- Optional price per product: price + package size + unit (g, kg, ml, L, oz, fl oz,
  count). Typed by the user, never guessed. Compute unit price locally (per 100 g /
  100 ml / per item) and show the % difference. Units must match (weight vs weight,
  volume vs volume); otherwise say they can't be compared on price.
- With prices, add a second line on the pricier product: "Worth it" / "Not worth it"
  / "Toss-up" + one line why (max 12 words), e.g. "Same stuff, 40% more per 100 g."
- Make all of this deterministic and unit-tested in a `CompareEngine` (no network):
  1. Anything the user avoids → the other one wins ("No <x> (you're avoiding)").
     If both have one, "Neither fits what you're avoiding."
  2. Else better verdict wins (good > okay > caution).
  3. Else fewer "watch" flags, then fewer "note" flags, then fewer "Need it? No".
  4. Still tied → "About the same"; if prices exist, the cheaper per unit is the
     better pick ("Same stuff, cheaper").
  Price verdict: pricier one is not the better pick → "Not worth it"; better pick and
  ≤ 50% more per unit → "Worth it"; better pick but > 50% more → "Toss-up".
  Reasons come from the rule that decided it; never invent reasons.
- Same tone: honest, no scare tactics, the other product is not "bad". Footer:
  prices are what you entered; check the shelf tag.
- Fully accessible: VoiceOver reads the answer and reasons first, then each side as
  one group; the answer works with Read aloud; never rely on color alone.

# My Shelf (past scans)
- Every result is saved automatically on device (SwiftData): label text, result JSON,
  date, editable product name. Nothing is uploaded; no accounts. Optional iCloud is
  out of scope.
- Shelf tab: list newest first, search by name or ingredient, pin "staples", swipe to
  delete, "Delete all" in Settings.
- Opening a saved item shows the stored result offline with no API call, plus
  "Scanned <date>". Older than 30 days: show "Rescan to check the recipe".
- "Rescan" on a saved item scans again and shows "What changed": added/removed
  ingredients and allergen or flag changes first (e.g. "New: sesame flour"). The
  diff is deterministic, unit-tested, and matched to the item the user chose (no
  fuzzy guessing which product it is).
- Compare can pick either product from the Shelf.
- When the "I'm avoiding..." list changes, re-check saved items locally against
  their stored allergens and show which ones now match.

# Ask an AI (ChatGPT / Claude / Gemini)
- On the result screen and on each ingredient card: "Ask more" → choose ChatGPT,
  Claude, or Gemini. Builds a short prompt, e.g. product ingredients + "Explain
  <ingredient> in plain words. What do regulators say about safe daily amounts?"
- User-initiated only. Show the exact text that will be shared before sending.
  Only the ingredient text goes, never photos.
- No API keys or SDKs for this. Open the app or website with the prompt prefilled
  where supported (ChatGPT `https://chatgpt.com/?q=`, Claude `https://claude.ai/new?q=`),
  URL-encoded. Gemini (or any URL that fails): copy the prompt to the clipboard,
  open `https://gemini.google.com/app`, and say "Prompt copied. Paste it."
  Keep these URL formats in one config place; also offer the system share sheet.
- `AskAIPromptBuilder` is unit-tested (encoding, length cap, no photo data).

# Purchased & daily amounts
- "I bought this" on a result or Shelf item adds it to Purchased with a package
  count; "I ate some" logs servings (default 1, editable). Changing either updates
  every total right away. Remove/undo supported. All on device.
- Amounts ONLY from numbers actually printed on the label. Claude extracts nutrition
  facts if they are in the scanned text (servings per pack, serving size, added
  sugar g, sodium mg, saturated fat g, caffeine mg); the user can edit or type them.
  Never estimate or invent amounts.
- Daily/weekly totals for those nutrients vs. general daily reference values
  (e.g. FDA Daily Values: added sugar 50 g, sodium 2,300 mg; caffeine ~400 mg for
  most adults), shown as plain numbers + a simple bar, not a score.
- Additives (sweeteners, colors, preservatives like nitrites): labels usually do not
  state amounts, so do NOT compute mg. Instead show how many servings this week
  contained each one, and the official reference limit as text, e.g.
  "Aspartame: in 3 servings this week. EFSA ADI 40 mg/kg body weight/day. Labels
  don't say how much is inside." Only compute vs. an ADI when the label states the
  amount, using an optional body weight the user enters (stored on device).
- Limits come from a bundled, versioned reference table (Resources/additive_limits.json)
  with the source (EFSA / JECFA / FDA) and URL for each entry. Start with a small,
  carefully sourced set; if a value can't be verified, leave it out. Show the source
  under every limit.
- Tone: calm. "Over the daily reference" is a fact, not a warning siren. Footer: general
  info, not medical advice; limits are for healthy adults; ask a professional for kids,
  pregnancy, or medical diets.

# Accessibility (hard requirements)
- Dynamic Type everywhere, plus an in-app A- / A+ control that persists.
- High contrast, light and dark mode, large tap targets (min 48pt).
- VoiceOver labels on everything; a "Read aloud" button using AVSpeechSynthesizer.
- Few words per screen. No dense paragraphs. Cards open by default.
- Respect Reduce Motion.

# Architecture
- SwiftUI + MVVM, Swift Concurrency, no third-party dependencies unless essential.
- Folders: App/, Features/{Scan,Result,Settings}/, Services/, Models/, Tests/.
- OCR on device first (Vision). Explanation via a small backend proxy that calls
  the Claude API. NEVER put an API key in the app or the repo. Build a
  `LabelExplainer` protocol with two implementations: `ClaudeProxyExplainer`
  (URL from config) and `MockExplainer` (fixtures) so everything works offline in tests.
- Request Claude for strict JSON matching the Codable models; decode defensively,
  retry once on invalid JSON, show friendly errors.
- Privacy: no accounts, no analytics. Photos stay on device except extracted text.
  Add NSCameraUsageDescription and a short privacy note in Settings.

# Definition of Done
- [ ] Project builds with zero warnings on the latest stable Xcode.
- [ ] Deployment target is iOS 17.0; unit + UI tests pass on an iPhone 11 simulator
      (on iOS 17 if that runtime is installed) and on iPhone 16.
- [ ] Scan, photo, and paste flows all work in the simulator with MockExplainer.
- [ ] Result screen shows every field above, with filter and verdict.
- [ ] Compare flow works in the simulator with MockExplainer: two products side by
      side, "Better pick" answer with simple reasons, optional prices with unit price
      and Worth it / Not worth it / Toss-up. CompareEngine unit tests cover every rule,
      ties, both-avoided, mismatched units, and missing prices. UI test: compare two
      pasted labels and see the better pick.
- [ ] My Shelf: results auto-saved, list/search/pin/delete, offline re-open, scan date,
      Rescan with "What changed" diff (unit-tested), Compare from Shelf, avoid-list re-check.
- [ ] Ask an AI: ChatGPT / Claude / Gemini handoff with preview, prefill or copy+open
      fallback, share sheet; AskAIPromptBuilder unit tests.
- [ ] Purchased: add/remove packages and servings, totals update instantly; nutrient
      totals only from label numbers; additive counts + sourced reference limits with no
      invented amounts; unit tests for totals and unit conversions. UI test: buy a
      product, change servings, see totals update.
- [ ] Unit tests: JSON decoding (valid, partial, malformed), view-model states,
      OCR text cleanup. UI test: paste text, get result, toggle filter.
- [ ] Accessibility audit passes: largest Dynamic Type size, VoiceOver, dark mode.
- [ ] Proxy client implemented; backend contract documented in docs/BACKEND.md.
- [ ] README with setup, run, and test steps. App icon and launch screen added.
- [ ] PROGRESS.md shows all tasks checked.

# Rules
- Small commits, one task per run. Don't refactor unrelated code.
- If blocked on something only a human can do (signing, API proxy URL, device
  testing), write it under "Blocked: needs human" in PROGRESS.md, continue with
  other tasks, and don't fake it.
- Don't delete tests to make them pass. Don't skip failing checks.
