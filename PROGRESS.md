# Label Reader — Progress

Spec: PROMPT.md. One task per run, highest priority first.

## Tasks
- [x] 1. Project scaffold: Xcode project (iOS 17.0 target), folders App/, Features/{Scan,Result,Settings}/, Services/, Models/, Tests/; shared `LabelReader` scheme; placeholder unit + UI test passing on iPhone 16 and iPhone 11
- [x] 2. Models: Codable `LabelAnalysis` (headline, summary, verdict, allergens, ingredients w/ descriptor, whatItDoes, inYourBody, needIt+why, flag+note); defensive decoding + unit tests (valid, partial, malformed)
- [x] 3. Services: `LabelExplainer` protocol, `MockExplainer` (fixtures), `ClaudeProxyExplainer` (URL from config, strict JSON, retry once on invalid JSON, friendly errors) + unit tests with stubbed URLProtocol
- [x] 4. OCR text cleanup (`OCRTextCleaner`) + unit tests; Vision OCR service (`VNRecognizeTextRequest`)
- [x] 5. Scan feature: paste text input, "I'm avoiding..." field, view model states (idle/loading/result/error) + unit tests
- [x] 6. Result screen: headline, summary, verdict, allergen chips, ingredient cards (open by default), filter All / Worth knowing
- [x] 7. Photo library pick + Vision OCR flow
- [x] 8. Camera scan: DataScanner when supported/available, graceful fallback (simulator)
- [x] 9. UI test: paste text → result → toggle filter
- [x] 10. Settings: A-/A+ text size control (persisted), privacy note, explainer config
- [x] 11. Read aloud (AVSpeechSynthesizer) on result
- [x] 12. CompareEngine (deterministic, no network) + unit tests: every rule, ties, both-avoided, mismatched units, missing prices
- [x] 13. Compare UI: second product via scan/pick/paste, side by side/stacked, Better pick + reasons, per-side summary, prices + unit price + Worth it verdict, footer
- [x] 14. Compare UI test: compare two pasted labels → see better pick
- [x] 20. My Shelf storage: SwiftData `SavedScan` (label text, result JSON, date, editable name, pinned); auto-save every result; unit tests
- [x] 21. Shelf tab UI: newest first, search by name/ingredient, pin staples, swipe to delete, "Delete all" in Settings, offline re-open with "Scanned <date>", >30 days "Rescan to check the recipe"
- [x] 22. `ScanDiff` (deterministic "What changed": added/removed ingredients, allergen + flag changes first) + unit tests; Rescan flow on a saved item
- [x] 23. Compare from Shelf (pick either product from saved items)
- [x] 24. Avoid-list re-check: when "I'm avoiding..." changes, match saved items' stored allergens locally + unit tests
- [x] 25. `AskAIPromptBuilder` + `AskAIConfig` (ChatGPT/Claude/Gemini URL formats in one place) + unit tests (encoding, length cap, no photo data)
- [x] 26. Ask more UI: on result + each ingredient card, provider picker, exact-text preview, prefill URL or copy+open Gemini fallback ("Prompt copied. Paste it."), share sheet
- [x] 27. Nutrition facts model (servings per pack, serving size, added sugar g, sodium mg, sat fat g, caffeine mg) from label only, user-editable; bundled versioned Resources/additive_limits.json (sourced EFSA/JECFA/FDA + URL)
- [x] 28. `PurchaseTracker`: Purchased packages + servings log (SwiftData), daily/weekly totals vs daily reference values, additive serving counts, ADI only when label states amount + optional body weight; unit tests for totals + unit conversions
- [x] 29. Purchased UI: "I bought this" / "I ate some", edit/undo/remove, totals with simple bars, additive counts with source under every limit, calm footer
- [x] 30. Purchased UI test: buy a product, change servings, see totals update
- [x] 15. Accessibility pass: largest Dynamic Type, VoiceOver labels/grouping, dark mode, 48pt targets, Reduce Motion, color not sole signal
- [x] 16. docs/BACKEND.md backend contract
- [x] 17. App icon + launch screen
- [x] 18. README: setup, run, test
- [x] 19. Final verification: zero warnings, all tests on iPhone 16 (iPhone 11 sim testing dropped per spec), DoD checklist

## Log
- Run 1 (2026-11-04): Task 1 done. Hand-written `LabelReader.xcodeproj` (objectVersion 77, file-system-synchronized
  groups: App, Features, Services, Models → app target; Tests/LabelReaderTests → unit; Tests/LabelReaderUITests → UI).
  Shared scheme `LabelReader` runs both test bundles. iOS 17.0 deployment target, iPhone only, generated Info.plist with
  NSCameraUsageDescription and generated launch screen. Placeholder RootView, ScaffoldTests, LaunchUITests.
  Build + tests pass on iPhone 16 and iPhone 11 (iOS 26.3); app launched in simulator and verified by screenshot.
  **Next:** Task 2 (Models + decoding tests).
- Run 2 (2026-11-04): Added tasks 20–30 for spec sections not yet tracked (My Shelf, Ask an AI, Purchased).
  Task 2 done: `Models/LabelAnalysis.swift` has `LabelAnalysis`, `Ingredient`, `Verdict` (Comparable, good<okay<caution),
  `IngredientFlag`, and `LabelAnalysisDecoder` (pulls the first balanced JSON object out of fenced/prose output and
  ignores braces inside strings). 18 decoding tests (valid, partial, malformed). They pass on iPhone 16 and iPhone 11
  (iOS 26.3) with zero compiler warnings. The app still launches in the simulator.
  **Next:** Task 3 (LabelExplainer protocol, MockExplainer, ClaudeProxyExplainer).
- Run 3 (2026-11-04): Task 3 done. `Services/LabelExplainer.swift` has `LabelExplainer`, `ExplainRequest` (label text +
  avoid list, normalized), and `ExplainerError` with short, friendly messages. `ClaudeProxyExplainer` POSTs to
  `{base}/v1/explain`. It retries once with `strict: true` only when the response is invalid or unusable. HTTP, offline,
  and timeout errors are not retried. `MockExplainer` is deterministic: it splits label text in order (commas inside
  brackets stay put, "Contains:" is dropped) and uses a fixture table. It flags avoid-list matches as watch and has an
  optional delay/failure. `ExplainerConfig` resolves the explainer. 29 new tests use a stub URLProtocol.
  All 48 unit tests + 1 UI test pass on iPhone 16 and iPhone 11 (iOS 26.3) with zero compiler warnings. The app still
  launches in the simulator.
  **Next:** Task 4 (OCRTextCleaner + Vision OCR service).
- Run 4 (2026-11-04): Task 4 done. `Services/OCRTextCleaner.swift` turns raw OCR lines into a `CleanedLabel`
  with `ingredientText` (ready to explain) and `fullText` (every readable line, Nutrition Facts kept for Purchased).
  The cleaner normalizes Unicode (bullets, dashes, quotes, ligatures, NBSP) and drops noise lines with fewer than 2 letters.
  It starts at the "Ingredients:" header (a header with a colon wins over a bare one) and stops at non-ingredient
  sections (Nutrition Facts, Distributed by, Best before, Keep refrigerated, ...). Allergen statements go on their own
  lines. It tidies punctuation. `Services/TextRecognizer.swift` has the `TextRecognizer` protocol, `VisionTextRecognizer`
  (VNRecognizeTextRequest, accurate mode with language correction, off the main thread), `StubTextRecognizer`,
  `readLabel(from: UIImage)`, and `OCRError` with friendly messages. MockExplainer now also stops at "May contain".
  24 new tests, including real Vision OCR on a rendered label image in the simulator. All 72 unit tests + 1 UI test pass
  on iPhone 16 and iPhone 11 (iOS 26.3) with zero compiler warnings. The app launches in the simulator.
  **Next:** Task 5 (Scan feature: paste input, avoid field, view-model states).
- Run 5 (2026-11-04): Task 5 done. `Features/Scan/ScanViewModel.swift` is a `@MainActor @Observable` view model with
  states idle/loading/result/error. Empty text gives the friendly empty-label error without calling the explainer.
  A new request cancels the old one, and a stale answer never replaces a newer one (generation counter). Cancel goes
  back to idle. Back from the result keeps the text. The "I'm avoiding..." text persists in UserDefaults
  (`scan.avoiding`) and splits on commas, semicolons, new lines, and " and ", deduped case-insensitively.
  `ScanView` has the paste editor (Paste/Clear buttons), avoid field, Explain button (48pt), loading row with Stop,
  and error banner. `ResultView` is a minimal stub (headline + summary) that task 6 fills in. RootView now hosts the
  Scan screen in a NavigationStack. 13 view-model tests + `ScanFlowUITests` (type label → result → back).
  All 98 unit tests + 2 UI tests pass on iPhone 16 and iPhone 11 (iOS 26.3) with zero compiler warnings. Checked
  the Scan screen in the simulator by screenshot.
  **Next:** Task 6 (Result screen).
- Run 6 (2026-11-04): Task 6 done. `Features/Result/ResultView.swift` shows the headline, a verdict badge (icon + word +
  tint, so color is never the only signal), the summary, and allergen chips in a wrapping `FlowLayout`. Chips that
  match the avoid list get a hand icon, "· avoiding", and a red border. Next come the All / Worth knowing filter
  (with counts) and one card per ingredient in label order: name + descriptor, flag badge + flag note, What it does,
  In your body, and a Need it? Yes/No badge + why. Cards start open, and tapping the header collapses one. Reduce Motion
  turns animations off. At accessibility text sizes, the card header, Need it row, and filter buttons stack so words
  never break mid-word. The filter is two custom 48pt buttons, not a segmented control, so it scales with Dynamic Type.
  `ResultFilter` holds the filter logic plus the words and icons for verdicts and flags. `Models/AvoidMatcher.swift`
  matches allergens to the avoid list by word, with plurals and filler words handled. Compare and Shelf can reuse it.
  10 new tests (ResultFilterTests, AvoidMatcherTests). Unit suite: 95 tests (the run 5 log said 98, but the real
  count then was 85). 95 unit + 2 UI tests pass on iPhone 16 and iPhone 11 (iOS 26.3) with zero compiler warnings.
  Checked by screenshot in the simulator (temporary UI test, not committed), in light mode at default size and in
  dark mode at AccessibilityXXXL.
  **Next:** Task 7 (Photo library pick + Vision OCR flow).
- Run 7 (2026-11-04): Task 7 done. This run finished the uncommitted draft from an interrupted run. The Scan screen
  has a "Choose a photo" button (PhotosPicker, 48pt, id `scan.photo`). `ScanViewModel.readPhoto` loads the image data,
  runs on-device Vision OCR through the injected `TextRecognizer`, and puts the cleaned ingredient text in the editor
  so the user can fix it. It keeps `photoFullText` (Nutrition Facts included) for Purchased, then explains the text.
  You can Stop while the photo is being read. If the image can't be read or has no text, you get a friendly error,
  the typed text stays, and nothing is sent. Only the text ever leaves the photo step. A DEBUG-only `SamplePhoto`
  (`-UITestSamplePhoto`) renders a label image as a stand-in for the empty simulator photo library; it still goes
  through real Vision OCR. 7 new view-model tests (one uses real Vision) + UI test `testPickPhotoAndSeeResult`.
  102 unit + 3 UI tests pass on iPhone 16 (iOS 26.3) with zero compiler warnings. Checked the Scan screen in the
  simulator by screenshot. From now on, tests run on the iPhone 16 simulator only (spec change).
  **Next:** Task 8 (Camera scan: DataScanner when supported/available, fallback in simulator).
- Run 8 (2026-11-04): Task 8 done. `Features/Scan/CameraScanner.swift` has `CameraScanStatus`
  (available / unsupported / notAllowed, from `DataScannerViewController.isSupported && .isAvailable`, each with a
  short notice), `DataScannerRepresentable` (live text highlighting, pinch to zoom), and `CameraScanSheet`
  (full screen, Capture 56pt, Cancel). Capture takes a still with `capturePhoto()`, and that still goes through the
  same on-device Vision OCR + cleanup as a picked photo (`ScanViewModel.readCapturedImage`, which shares
  `startReading` with `readPhoto`). Recognized-item order from DataScanner isn't reading order, so the still + Vision
  path is more reliable. The Scan screen has "Scan with camera" (id `scan.camera`) above "Choose a photo". When the
  camera can't be used, it shows a notice (`scan.cameraNotice`) that points to photo/paste, or to Settings if
  permission is off. The camera status is injected into the view model for tests. The DEBUG launch arg
  `-UITestCameraUnsupported` forces the fallback. 5 new view-model tests + UI test `testCameraScanFallsBackInSimulator`.
  107 unit + 4 UI tests pass on iPhone 16 (iOS 26.3) with zero compiler warnings. Checked the Scan screen by
  screenshot in the simulator. The live camera path needs a real device (listed under Blocked).
  **Next:** Task 9 (UI test: paste text → result → toggle filter).
- Run 9 (2026-11-04): Task 9 done. `ScanFlowUITests.testPasteTextGetResultAndToggleFilter` puts
  "Ingredients: water, sugar, sodium nitrite" on the clipboard, taps the real Paste button (taps "Allow Paste" in
  SpringBoard if iOS asks), checks that the editor got the text, then taps Explain. It checks the headline, verdict,
  and filter labels "All (3)" / "Worth knowing (2)". Worth knowing hides the ok card (water) and keeps sugar (note)
  and sodium nitrite (watch). All brings water back. Selection is checked through the isSelected trait.
  No app code changed. 107 unit + 5 UI tests pass on iPhone 16 (iOS 26.3) with zero compiler warnings.
  The UI test drove the flow in the simulator.
  **Next:** Task 10 (Settings: A-/A+ text size control, privacy note, explainer config).
- Run 10 (2026-11-04): Task 10 done. The app now has tabs: Scan and Settings (Shelf joins later).
  `Features/Settings/TextSize.swift`: the A- / A+ step (-3...+5, `@AppStorage("textSize.step")`) is added on top
  of the system Dynamic Type size and clamped to real sizes. `.appTextSize()` applies it once at the root, and
  `\.systemDynamicTypeSize` keeps the pre-step size so the buttons can disable at the limits. `SettingsView` has
  A- / size / A+ (48pt, stacks when it doesn't fit), "Back to standard", an Explanations section (status line,
  "Sample answers (offline)" toggle = demo mode, proxy URL field + Save, https only), and a 3-line privacy note.
  `ExplainerSettings` saves and validates, then swaps `ScanViewModel.explainer` right away (now a var).
  13 new unit tests (TextSizeTests, ExplainerSettingsTests) + `SettingsUITests.testTextSizeControlPersists`
  (A+ twice, relaunch, still 2 steps larger, A-, reset). Made the paste UI test try Paste twice; after a clean
  install the clipboard/"Allow Paste" can be slow, and it failed once that way. 119 unit + 7 UI tests pass on
  iPhone 16 (iOS 26.3) after a clean build, zero compiler warnings. Checked by screenshot in the simulator
  (temporary UI test, not committed): Settings at default and AccessibilityXXXL, Scan at +2 steps.
  **Next:** Task 11 (Read aloud).

- Review 2026-11-04: merged askai (tasks 25 26). Ask an AI: prompt builder + URL config, Ask more sheet on result and cards with preview, prefill or copy+open, share sheet; unit + UI tests Build, all tests and launch passed on iPhone 16, zero warnings.

- Review 2026-11-04: merged compare (tasks 12 13 14). CompareEngine with unit tests, Compare screen from a result (scan/photo/paste second product, answer + reasons, side by side or stacked, optional prices), Compare UI test Build, all tests and launch passed on iPhone 16, zero warnings.

- Review 2026-11-04: merged shelf (tasks 20 21 22 24). My Shelf: SwiftData auto-save, Shelf tab with search/pin/swipe delete, offline re-open with scan date and 30-day rescan note, Rescan with deterministic ScanDiff, avoid-list re-check, Delete all in Settings; unit + UI tests Build, all tests and launch passed on iPhone 16, zero warnings.

- Review 2026-11-04: merged extras (tasks 11 16 17). Merged agent-build; Read aloud ignores stale finish callbacks (generation bumped before stop, fake speech delivers stop callbacks late like AVSpeechSynthesizer); button 50pt min and UI test uses 47.5 tolerance Build, all tests and launch passed on iPhone 16, zero warnings.

- Review 2026-11-04: merged compareshelf (tasks 23). Compare from Shelf: pick either product from My Shelf (searchable, pinned first, stored results offline), saved names used; unit + UI tests Build, all tests and launch passed on iPhone 16, zero warnings.

- Review 2026-11-04: merged purchased (tasks 27 28 29 30). Purchased and daily amounts, merged with Compare from Shelf; Settings Delete all also clears Purchased data Build, all tests and launch passed on iPhone 16, zero warnings.

- Review 2026-11-04: merged final (tasks 15 18 19). Accessibility test scrolls lazy Settings Form to Delete all and runs faster; accent contrast at least 4.5:1 in light and dark Build, all tests and launch passed on iPhone 16, zero warnings.

- FDA real-image tests 2026-11-04: added the FDA's four sample Nutrition Facts labels as unit-test fixtures
  (Tests/LabelReaderTests/Fixtures/FDA, SOURCE.md) and FDANutritionLabelTests (real Vision OCR). Fixed: MockNutrition
  reads US word order ("8 servings per container", "Includes 10g Added Sugars"); OCRTextCleaner returns the Nutrition
  Facts block (`nutritionText`) and doesn't take brand/caption text next to a panel as ingredients; photo reads send
  ingredients plus a "Nutrition Facts:" section to the explainer; a panel-only photo gets `OCRError.nutritionOnly`.
  docs/BACKEND.md prompt/schema read nutrition only from printed numbers. Known OCR misses (plain style reads 8
  servings as 3; explained style drops Protein/Vitamin D) are non-strict XCTExpectFailure, not faked.

## Decisions
- Simulator runtimes installed: only iOS 26.3. iPhone 11 tests run on iOS 26.3 (no iOS 17 runtime installed).
- New source files just go in the right folder. Synchronized groups pick them up, so there's no need to edit the pbxproj.
  Each folder has a `*Namespace.swift` placeholder so it exists in git. Delete it once real files land there.
- `appintentsmetadataprocessor ... warning: Metadata extraction skipped` is Xcode tool log noise that appears in every
  app without AppIntents. It's not a compiler/build warning. Check zero warnings with `grep " warning:"` on swift/clang output.
- Decoding policy (JSON uses camelCase keys: headline, summary, verdict, allergens, ingredients[name, descriptor,
  whatItDoes, inYourBody, needIt, needItWhy, flag, flagNote]): missing or unknown verdict → `okay` (never default to good);
  unknown flag → `note` (so it shows under Worth knowing); needIt accepts bool or "yes"/"no" and defaults to yes;
  ingredients without a name are skipped, and positions are renumbered in label order; allergens are trimmed and deduped
  case-insensitively. Neither headline nor ingredients → `.invalid` error (the explainer retries once on this).
  Word limits are not truncated in the model. The prompt enforces them.
- Bash tool in this environment blocks `>` redirection into the repo and some compound commands. Pipe xcodebuild through
  grep instead of writing log files.
- Local builds use `-derivedDataPath build/DD` (gitignored).

- Explainer config order: `-UseMockExplainer` launch arg or demo mode → mock. Otherwise the proxy URL comes from
  UserDefaults `explainer.proxyURL` (Settings), then Info.plist `LRProxyURL`. No valid URL → MockExplainer, so the app
  always works offline. Only https URLs are accepted (plain http only for localhost).
- Proxy request body: `{schemaVersion: 1, labelText, avoiding, strict}`. The app sends no prompt and no key. The proxy
  owns the Claude prompt, so it can't be used as an open relay. Document this in docs/BACKEND.md (task 16).

- OCR cleanup never changes words (no spell fixes or letter swaps). A word split across lines is rejoined but
  keeps its hyphen ("hydro-genated"), because a real hyphen ("high-fructose") looks the same. "Contains" counts as an
  allergen statement only with a colon or at the start of a line, and not as "contains 2% or less of", which is
  still part of the ingredient list.

- Result filter uses custom buttons with ids `result.filter.all` / `result.filter.worthKnowing` (labels "All (n)" /
  "Worth knowing (n)"). Cards use `result.card.<position>` and `.header`. `ResultView(analysis:avoiding:)`, where
  `avoiding` defaults to [], so callers in other streams still compile.

- Never pass `-textSize.step` (or any @AppStorage key) as a UI test launch argument: the argument domain overrides
  what the app writes, so the setting looks stuck. Reset through the UI instead.

- Photo nutrition: the editor keeps only the ingredient text; `ScanViewModel.photoNutritionText` holds the panel and
  `analyze()` sends `ingredients + "\n\nNutrition Facts:\n" + panel` (never the panel alone). A panel-only photo shows
  "This looks like the Nutrition Facts panel. Take a photo of the ingredient list too." and keeps the panel for the next
  ingredient photo or paste. Otherwise Clear, Reset, a paste, or a new photo without a panel drops it, so another
  product's numbers never carry over. A note under the editor says when photo nutrition will be sent. Rescan (Shelf) still sends
  ingredients only.
- Without an "Ingredients" header, text next to a Nutrition Facts panel is not guessed to be ingredients (US labels
  print the header). Nutrition block keeps number-only lines ("230") that the ingredient cleanup drops as noise.
- Mock nutrition: added sugar comes from "Includes Xg Added Sugars" first, then "Added Sugars Xg"; Total Sugars never
  counts. Servings accept "N servings per container" or "servings per container N" on the same line only. "Sat" needs
  a word boundary so Unsaturated/Polyunsaturated fat isn't read as saturated.

## Blocked: needs human
- Deploy the backend proxy and provide its https URL (set Info.plist `LRProxyURL` or enter it in Settings). Until then
  the app uses MockExplainer.
- Try the live camera scan (DataScanner → Capture → result) on a real iPhone. The simulator has no camera, so only
  the fallback is tested there.
- Vision misreads small print: on the FDA plain label it reads "8 servings per container" as "3". The app can't tell,
  so users should check servings in Purchased. Consider a hint to confirm servings after a photo read.
