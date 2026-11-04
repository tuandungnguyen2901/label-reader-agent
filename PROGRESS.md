# Label Reader — Progress

Spec: PROMPT.md. One task per run, highest priority first.

## Tasks
- [x] 1. Project scaffold: Xcode project (iOS 17.0 target), folders App/, Features/{Scan,Result,Settings}/, Services/, Models/, Tests/; shared `LabelReader` scheme; placeholder unit + UI test passing on iPhone 16 and iPhone 11
- [ ] 2. Models: Codable `LabelAnalysis` (headline, summary, verdict, allergens, ingredients w/ descriptor, whatItDoes, inYourBody, needIt+why, flag+note); defensive decoding + unit tests (valid, partial, malformed)
- [ ] 3. Services: `LabelExplainer` protocol, `MockExplainer` (fixtures), `ClaudeProxyExplainer` (URL from config, strict JSON, retry once on invalid JSON, friendly errors) + unit tests with stubbed URLProtocol
- [ ] 4. OCR text cleanup (`OCRTextCleaner`) + unit tests; Vision OCR service (`VNRecognizeTextRequest`)
- [ ] 5. Scan feature: paste text input, "I'm avoiding..." field, view model states (idle/loading/result/error) + unit tests
- [ ] 6. Result screen: headline, summary, verdict, allergen chips, ingredient cards (open by default), filter All / Worth knowing
- [ ] 7. Photo library pick + Vision OCR flow
- [ ] 8. Camera scan: DataScanner when supported/available, graceful fallback (simulator)
- [ ] 9. UI test: paste text → result → toggle filter
- [ ] 10. Settings: A-/A+ text size control (persisted), privacy note, explainer config
- [ ] 11. Read aloud (AVSpeechSynthesizer) on result
- [ ] 12. CompareEngine (deterministic, no network) + unit tests: every rule, ties, both-avoided, mismatched units, missing prices
- [ ] 13. Compare UI: second product via scan/pick/paste, side by side/stacked, Better pick + reasons, per-side summary, prices + unit price + Worth it verdict, footer
- [ ] 14. Compare UI test: compare two pasted labels → see better pick
- [ ] 15. Accessibility pass: largest Dynamic Type, VoiceOver labels/grouping, dark mode, 48pt targets, Reduce Motion, color not sole signal
- [ ] 16. docs/BACKEND.md backend contract
- [ ] 17. App icon + launch screen
- [ ] 18. README: setup, run, test
- [ ] 19. Final verification: zero warnings, all tests on iPhone 16 + iPhone 11, DoD checklist

## Log
- Run 1 (2026-11-04): Task 1 done. Hand-written `LabelReader.xcodeproj` (objectVersion 77, file-system-synchronized
  groups: App, Features, Services, Models → app target; Tests/LabelReaderTests → unit; Tests/LabelReaderUITests → UI).
  Shared scheme `LabelReader` runs both test bundles. iOS 17.0 deployment target, iPhone only, generated Info.plist with
  NSCameraUsageDescription and generated launch screen. Placeholder RootView, ScaffoldTests, LaunchUITests.
  Build + tests pass on iPhone 16 and iPhone 11 (iOS 26.3); app launched in simulator and verified by screenshot.
  **Next:** Task 2 (Models + decoding tests).

## Decisions
- Simulator runtimes installed: only iOS 26.3. iPhone 11 tests run on iOS 26.3 (no iOS 17 runtime installed).
- New source files just go in the right folder. Synchronized groups pick them up, so there's no need to edit the pbxproj.
  Each folder has a `*Namespace.swift` placeholder so it exists in git. Delete it once real files land there.
- `appintentsmetadataprocessor ... warning: Metadata extraction skipped` is Xcode tool log noise that appears in every
  app without AppIntents. It's not a compiler/build warning. Check zero warnings with `grep " warning:"` on swift/clang output.
- Local builds use `-derivedDataPath build/DD` (gitignored).

## Blocked: needs human
