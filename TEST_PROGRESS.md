# Test progress

## Run 1 (finished: tabs; running: scan, result, onboarding)
- Backend: typecheck OK, 73/73.
- iOS unit: 359/359. UI: 2 failures (not re-run individually).
- Fixes: none.
- Waiting on scan: AccessibilityUITests.testMainScreensAtLargestTextSize — "scan.paste" not hittable at largest text size.
- Waiting on onboarding: SettingsUITests.testTextSizeControlPersists — "Privacy note is shown" assertion fails (Settings).
- Blocked marker written: logs/TESTS_BLOCKED-tabs

## Run 2 (finished: onboarding; running: scan)
- Backend: typecheck OK, 73/73. iOS unit: 359/359. UI: 20/20 (full run green).
- Fixes (tests only):
  - SettingsUITests: scroll to the privacy note (the Intro section made the list longer).
  - AccessibilityUITests: more swipes for result.readAloud (stacked bar sits below a long result); scroll to shelf.row (tall avoid banner at largest text); re-tap result order buttons (a tap during list coasting is swallowed).
- Left: nothing. Green marker: logs/TESTS_GREEN-onboarding

## Run 3 (finished: result; running: scan, onboarding)
- Backend: typecheck OK, 73/73. iOS: 379/379 passed (359 unit + 20 UI), 0 failures.
- Fixes: none needed.
- Left: nothing. Green marker: logs/TESTS_GREEN-result

## Run 4 (finished: scan; running: none)
- Backend: typecheck OK, 73/73. iOS full run: 378/379 passed.
- Failure: AccessibilityUITests.testMainScreensAtLargestTextSize, "Importance order selected". Passed when re-run alone, so flaky (it passed in runs 2 and 3). Not chased.
- Fixes: none.
- Left: the flaky test above only. Blocked marker: logs/TESTS_BLOCKED-scan
