# Label Reader

A native iOS app (SwiftUI) that reads a food ingredient label and explains every ingredient in short, plain words.

- **Scan** with the camera (VisionKit DataScanner), **pick a photo**, or **paste** the text. Text is read on the
  phone with Vision. Add an optional "I'm avoiding..." list (vegan, peanuts, low sugar).
- **Result**: headline, 2-sentence summary, verdict (good / okay / caution), allergen chips, and one card per
  ingredient in label order: what it does, what it does in your body, "Need it?", and an ok / note / watch flag.
  Filter: All / Worth knowing. **Read aloud** reads the whole result.
- **Compare**: pick a second product and get "Better pick: ..." with up to 3 short reasons. Add prices to see the
  unit price and "Worth it / Not worth it / Toss-up".
- **My Shelf**: every result is saved on the phone. Search, pin staples, delete, re-open offline, and **Rescan**
  to see "What changed". When your avoid list changes, saved items are checked again.
- **Ask an AI**: hand an ingredient question to ChatGPT, Claude, or Gemini. You see the exact text first.
- **Purchased**: "I bought this" and "I ate some". Daily and weekly totals only from numbers printed on the label,
  against FDA Daily Values, plus additive serving counts with sourced EFSA / FDA limits.
- **Accessibility**: Dynamic Type up to the largest sizes, an in-app A- / A+ control, VoiceOver labels, 48pt
  tap targets, light and dark mode, Reduce Motion.

## Requirements

- Xcode 26.x (built and tested with Xcode 26.3).
- iOS 17.0 deployment target. iPhone 11 and newer (iPhone only).
- No third-party dependencies.

## Setup

```sh
git clone <this repo> && cd label-reader
open LabelReader.xcodeproj
```

Pick the shared **LabelReader** scheme. To run on a real iPhone, set your own team under
Signing & Capabilities (and change the bundle id `com.labelreader.LabelReader` if needed).

## Run in the simulator

Pick an iPhone simulator (for example iPhone 16) and press Run. With no proxy configured the app uses
**MockExplainer**, a deterministic offline explainer built from fixtures, so every flow works without a network.

The simulator has no camera. "Scan with camera" then shows a notice and points you to photo pick or paste.

Launch arguments (Edit Scheme > Run > Arguments) used by the tests and handy for demos:

| Argument | Effect |
|---|---|
| `-UseMockExplainer` | Always use MockExplainer, even if a proxy URL is set. |
| `-InMemoryShelf` | My Shelf and Purchased live in memory: start empty, nothing saved. |
| `-UITestSamplePhoto` | (Debug) "Choose a photo" uses a rendered sample label, read with real Vision OCR. |
| `-UITestCameraUnsupported` | (Debug) Act as if the camera can't be used. |
| `-UITestSilentSpeech` | Read aloud makes no sound (for tests). |
| `-UITestDisableAnimations` | Turns off UIKit animations so UI tests settle faster. |
| `-AskAIFakeOpener` | Ask an AI records the URL instead of opening another app (for tests). |
| `-UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityXXXL` | Launch at the largest text size. |

"Sample answers (offline)" in Settings also switches to MockExplainer.

## Configure the proxy URL

Explanations come from a small backend proxy that calls the Claude API. **The app never holds an API key.**
The contract and an example proxy are in [docs/BACKEND.md](docs/BACKEND.md).

Give the app the proxy's https URL in either place (Settings wins):

1. **Settings tab** > Explanations > type the address > **Save address**.
2. **At build time**: add `LRProxyURL` (String, for example `https://label-proxy.example.workers.dev`) to
   `Config/Info.plist`.

Only https URLs are accepted (plain http only for `localhost` / `127.0.0.1`). With no valid URL the app falls
back to MockExplainer.

## Tests

Unit tests (`Tests/LabelReaderTests`) cover JSON decoding, the proxy client (stubbed URLProtocol), OCR cleanup,
view-model states, CompareEngine, ScanDiff, the Shelf store, avoid-list re-check, AskAIPromptBuilder,
PurchaseTracker totals and unit conversions, Read aloud, and Settings. UI tests (`Tests/LabelReaderUITests`)
cover paste > result > filter, photo pick, camera fallback, Settings, Read aloud, Compare, Compare from Shelf,
Ask an AI, My Shelf, Purchased, and an accessibility walk at the largest text size.

**Xcode**: pick an iPhone 16 simulator and press Cmd-U (Product > Test).

**Command line**:

```sh
# everything (unit + UI)
xcodebuild -scheme LabelReader -destination 'platform=iOS Simulator,name=iPhone 16' test

# unit tests only
xcodebuild -scheme LabelReader -destination 'platform=iOS Simulator,name=iPhone 16' \
  -only-testing:LabelReaderTests test

# compile only, no simulator
xcodebuild -scheme LabelReader -destination 'generic/platform=iOS Simulator' build-for-testing
```

## Project structure

```
App/                 App entry, tabs (RootView), assets, Resources/additive_limits.json
Features/Scan/       Scan screen, camera (DataScanner), photo pick, ScanViewModel
Features/Result/     Result screen, ingredient cards, filter, Read aloud
Features/Compare/    Compare screen, second-product input, Shelf picker, CompareViewModel
Features/Shelf/      My Shelf list, saved item, Rescan + What changed
Features/AskAI/      Ask more sheet and handoff to ChatGPT / Claude / Gemini
Features/Purchased/  Purchased list, item screen, totals, I bought this / I ate some
Features/Settings/   Settings, A- / A+ text size
Services/            LabelExplainer, ClaudeProxyExplainer, MockExplainer, Vision OCR, OCRTextCleaner,
                     CompareEngine, ShelfStore, PurchaseTracker, AskAIPromptBuilder, speech
Models/              LabelAnalysis (Codable), NutritionFacts, ScanDiff, SwiftData models
Tests/               LabelReaderTests (unit), LabelReaderUITests (UI)
docs/BACKEND.md      Backend proxy contract
Config/Info.plist    Extra Info.plist keys (launch screen; add LRProxyURL here)
```

Architecture: SwiftUI + MVVM with `@Observable` view models, Swift Concurrency, and SwiftData for My Shelf and
Purchased. New source files only need to go in the right folder (file-system-synchronized groups).

## Privacy

- No accounts, no analytics, no tracking.
- Photos stay on the phone. Only the extracted label text and your avoid list are sent to the proxy.
- My Shelf, Purchased, and your optional body weight are stored only on the phone. Settings > "Delete all saved
  scans" removes My Shelf and Purchased.
- Ask an AI sends nothing until you tap, and only the text you saw in the preview. Never photos.
- Additive limits come from a bundled, versioned table with the source (EFSA / FDA) and link for each value.
  The app never estimates amounts the label doesn't print. General info, not medical advice.

## Blocked: needs human

- **Deploy the backend proxy** (see docs/BACKEND.md) and set its https URL (Info.plist `LRProxyURL` or Settings).
  Until then the app uses MockExplainer.
- **Signing**: set a development team to run on a device or ship.
- **Real-device camera test**: try the live camera scan (DataScanner > Capture > result) on a real iPhone. The
  simulator has no camera, so only the fallback is tested there.

## How this was built

The app was built by a Claude Code agent loop:

1. Put PROMPT.md, PROGRESS.md and loop.sh in an empty folder, then `git init && git checkout -b agent-build`.
2. Install Xcode and Claude Code (`claude` must work in your terminal).
3. Run `./loop.sh`.

The loop runs Claude Code repeatedly with PROMPT.md. Each run does one task, builds, tests, updates PROGRESS.md,
and commits. It stops when a file named DONE appears, or after 60 runs (edit MAX in loop.sh). PROGRESS.md has
the task list, decisions, and the "Blocked: needs human" items.
