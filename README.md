# ClockMark

[![iOS tests](https://github.com/keremsek99-wq/clockmark-ios/actions/workflows/ios-check.yml/badge.svg)](https://github.com/keremsek99-wq/clockmark-ios/actions/workflows/ios-check.yml)

SwiftUI · iPhone · iOS 17+ · 1.0.0 (11)

ClockMark turns shift records into weekly gross pay estimates. Track breaks, overnight shifts and different job rates with the timer or enter shifts manually.

## Log your first shift

1. Enter **Your hourly rate** in USD.
2. Tap **Clock in now** to start the timer. Use **Break** and **Resume** for unpaid time, then **Stop & review**.
3. Check your times and break minutes, then tap **Save**. For a shift you already worked, choose **Log a finished shift** instead and enter both times.

## Log your next shift

If the last completed shift matches a saved job, the clock-in button shows its current rate and name. Tap **Jobs** to switch, or start that job in one tap. A running timer takes priority.

Already finished the same hours today? Tap **Copy hours to** and check the date, break, job and pay before tapping **Save**. The shortcut appears only after the previous shift's finish time, and only if the hours are free. An overnight shift ending today starts yesterday. A job without a saved profile keeps its previous rate in the draft. **Add shift** opens a blank entry for today in the current week. Tap a day in the chart to choose another date.

**Sign and share this week** opens the report for your saved hours. Tracking, overtime rules, payslip comparisons and report previews are free. Sharing the PDF or CSV needs Pro. Estimates use your rules and exclude payroll deductions. Records stay on the device.

**Payslip check.** Enter the gross amount from a payslip in the report. ClockMark compares it with your hours and tests single causes: no overtime premium, a missing shift, a deducted break, another overtime rule or hours averaged over two weeks. A cause appears only if it lands within USD 1 of the payslip. In **Pay rules and jobs**, set **Payslip covers** to two weeks for biweekly pay. Overtime still counts week by week. Pay trends compares one-week payslips only.

**First visit.** Enter an hourly rate and turn on **I work in California** if it applies. The Pro offer appears once, after the first saved shift or a checked sample payslip, and closes with **Continue free**.

**Clock-out reminder.** While the timer runs, tap **Remind me to clock out** and pick 4 to 12 hours. It is a local notification and the choice carries over to the next shift.

**Backup.** Save a JSON file from **Pay rules and jobs** and restore it on another phone. Restoring replaces the hours on that phone after a confirmation.

**Overtime rules.** Choose weekly, daily or **CA**. The CA rule combines 8 hours a day, 40 hours a week, double time after 12 hours and the seventh-day rule. If shifts in a week have different rates, overtime uses the weighted average of those rates ([29 CFR 778.115](https://www.law.cornell.edu/cfr/text/29/778.115)). Pick **Rate of that shift** in **Pay rules and jobs** if you agreed to that with your employer.

**Sample week.** Before logging your own shifts, choose **Find the missing $70 in a sample payslip → Compare your payslip → Enter gross**. Leave **All jobs** selected, enter `1260` and tap **Save**. The entered amount is USD 70 below the estimated gross of USD 1,330. Sample changes clear on exit. Signing and exporting require your own hours.

## Try the Pro example

Tap the info icon to open **Privacy & purchases → See what Pro includes**. Tap **Show the math** on the free payslip example. Tap **Continue free** to leave it.

A one-time Pro purchase (USD 14.99) explains a payslip difference, shares signed weekly PDF and CSV timesheets and unlocks comparisons across 4, 8 or 12 weeks, job filters and a summary CSV. The weekly log also shows **Pay trends** once two weeks have entries in the last 12 weeks.

A pending approval stays visible when you close and reopen the offer during the session. If a request was declined, the recheck only looks for existing access. It does not initiate another purchase.

## Run locally

1. Open [ClockMark.xcodeproj](ClockMark.xcodeproj) in Xcode on macOS. Select the **ClockMark** scheme and an iPhone simulator running iOS 17 or later.
2. Press **⌘R** to run or **⌘U** to run the [XCTest suite](Tests).
3. To simulate the one-time purchase, open **Edit Scheme → Run → Options → StoreKit Configuration** and select [Pro.storekit](Pro.storekit). Use **Restore purchases** to check access after relaunch.
4. Launch a Debug build on the iPhone simulator with `--preview-return` to see the return screen with three example shifts held in memory. Tap **Copy hours to Dec 17** and verify the eight paid hours at $28/h. Cancel to leave the week unchanged, or save to see the weekly total update. Remove the argument to resume normal storage.

Open the downloaded [Turkish browser demo](preview/ClockMark.html) with JavaScript enabled. It stores data separately from the iOS app.

## App Store review requests

Each save that adds one or more new paid shifts counts once. Edits and sample shifts do not count.

The [review logic](Sources/ProAccess.swift) requires four completions at least 30 seconds apart and 24 hours since the first. It pauses for 15 minutes in the current session after viewing an offer or interacting with checkout and waits for a quiet moment with no keyboard, modal or purchase in progress. Requests are limited to one per version, at least 120 days apart, and three per rolling year. StoreKit decides whether to show a prompt. TestFlight suppresses it.

## Checks

On each pull request the workflow also walks through the first day on a clean simulator ([UI test](UITests/FirstVisitUITests.swift)). It uses the local StoreKit catalog.

`--preview-limit` opens the screen where the free edition ends.

Run `python3 tools/check.py` to validate the project and StoreKit settings. Test the browser demo with `node --test tools/*.test.cjs` on Node.js 22+.

On pushes and pull requests to `main`, the [iOS workflow](.github/workflows/ios-check.yml) runs both checks, verifies an unsigned iPhone Release archive and runs XCTest on a simulator. The `ClockMark-launch` artifact keeps four screenshots for 14 days. `ClockMark.png` shows first launch, `ClockMark-return.png` shows a return visit and `ClockMark-pro.png` shows the Pro example. To open that screen directly, pass `--preview-pro` to a Debug build in Simulator.

## Release checks and internal testing

Before external testing, verify the app record for `com.keremsekerci.clockmark` and the non-consumable product `com.keremsekerci.clockmark.pro` in App Store Connect. Xcode’s local catalog applies only to Debug launches.

Run the [TestFlight workflow](.github/workflows/testflight.yml) manually on `main`. Restrict the `testflight` environment to `main` with a trusted reviewer before adding these credentials.

| Environment secret | Value |
| --- | --- |
| `IOS_DIST_P12_BASE64` | Apple Distribution certificate and private key as base64-encoded PKCS#12 |
| `IOS_DIST_P12_PASSWORD` | Password for the PKCS#12 file |
| `PROFILE_APP_BASE64` | Base64-encoded App Store provisioning profile for this app and certificate |
| `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8_BASE64` | Team App Store Connect API key ID, issuer ID and base64-encoded private key for upload only |

Use an unused build number. `export-only` verifies the signed archive, exports an IPA and discards it. `upload-internal` sends the build to Apple for internal testing. Check processing and manage testers in App Store Connect. The workflow neither invites testers nor submits to App Review.

**First device check** — Log an overnight shift with a break, relaunch the app, then verify the weekly pay estimate and export. Save a backup to Files, delete a shift and restore it from **On My iPhone**.
