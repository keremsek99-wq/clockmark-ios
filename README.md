# ClockMark

[![iOS tests](https://github.com/keremsek99-wq/clockmark-ios/actions/workflows/ios-check.yml/badge.svg)](https://github.com/keremsek99-wq/clockmark-ios/actions/workflows/ios-check.yml)

SwiftUI · iPhone · iOS 17+ · 0.3.0

ClockMark turns shift records into weekly gross pay estimates. Track breaks, overnight shifts and different job rates with the timer or enter shifts manually.

## Check a sample payslip

1. Select **Explore a sample week**. The example has 45 paid hours at $28 per hour with a 40-hour threshold and 1.5× overtime.
2. Open **Compare your payslip** and select **Enter gross**. Enter `1260` for all jobs and save.
3. The weekly estimate is **$1,330**. The sample payslip is **$70 lower**. Review the shifts before exporting the weekly PDF or CSV.

The timer, shift editor, overtime settings, payslip comparisons and weekly reports are free. **Pay trends** is the optional Pro feature. It compares 4, 8 or 12 weeks and exports a summary CSV.

Shifts and payslip entries are stored on the device. Estimates use the configured rules and US dollars. They exclude tax and other payroll deductions.

## Run locally

1. Open [ClockMark.xcodeproj](ClockMark.xcodeproj) in Xcode on macOS. Select the **ClockMark** scheme and an iPhone simulator running iOS 17 or later.
2. Press **⌘R** to run or **⌘U** to run the [XCTest suite](Tests).
3. To test the one-time Pro purchase locally, check **Edit Scheme → Run → Options → StoreKit Configuration** and select [Pro.storekit](Pro.storekit). Use **Restore purchases** to check access after relaunch.

For a separate Turkish browser demo, download [ClockMark.html](preview/ClockMark.html) and open it in a browser with JavaScript enabled. The demo and the iOS app have independent local data.

## Checks

Run `python3 tools/check.py` to validate the project and purchase configuration. GitHub Actions runs these checks and the XCTest suite on an iPhone simulator for pushes and pull requests to `main`.

With Node.js 22 or newer, run `node --test tools/*.test.cjs` for the browser demo tests. These tests use only built-in Node modules.
