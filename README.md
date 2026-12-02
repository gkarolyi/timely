# Timely

A native macOS time tracker: start and switch from the menu bar and review or correct time in a compact journal.

## Build and run

Use Xcode 27 to build against the macOS 27 SDK and preview the current system appearance. The deployment target is macOS 15. The app uses standard controls and system backgrounds rather than custom glass effects.

1. Install [mise](https://mise.jdx.dev/getting-started.html), then run `mise trust` and `mise install` in this repository to install the pinned [XcodeGen](https://github.com/yonaskolb/XcodeGen) version. Xcode and its SDK must be installed separately.
2. Run `mise exec -- xcodegen generate` and `open Timely.xcodeproj`. If the project was already open, regenerate and reopen it to pick up the local-build settings.
3. Select the **Timely** scheme and **My Mac**, then press `⌘R`. Look for the stopwatch in the menu bar. Run `swift test` separately for the package tests.

No Apple account, development team, or paid membership is required. The app uses ad-hoc signing (**Sign to Run Locally**) without App Group entitlements. Do not enable automatic signing or select a team. The desktop widget is excluded from this build; its source remains in `Widget/` for future work.

## Workflow and shortcuts

- Click the menu bar stopwatch, or choose **Timely → Open Project Picker** (`⌘P`) while Timely is frontmost. The popover shows the current timer and recently tracked projects. Type a project name, use `↑`/`↓` to select a result or the create action, and press Return. While tracking, press Return in an empty picker to stop; Escape dismisses the picker without changing anything.
- Open the journal from the picker, the Dock, or **Timely → Open Journal** (`⌘J`). `⌘1` selects By Day and `⌘2` selects All Time. Navigate table rows with the arrow keys. Return or double-click opens a summary or edits a session. `⌘[` goes back; Escape cancels a sheet. **Edit → Edit Session…** (`⌘E`) also opens the selected session.
- The journal counts completed sessions only. By Day shows daily totals and splits elapsed time at each local day boundary; All Time shows totals for each project. A running session appears in totals after it stops. Drill-down shows each contributing session’s actual start, stop, and full duration. Overlaps are counted as recorded. Closing the journal, sleeping, or quitting does not stop the active session.

## Raycast Quicklinks

| Action | Link |
| --- | --- |
| Open the picker | `timely://start` |
| Start the most recent project | `timely://start-recent` |
| Start or switch directly | `timely://start?project=<stable-project-id>` |
| Stop | `timely://stop` |
| Open the journal | `timely://journal` |

Select a project summary row and choose **Edit → Copy Raycast Quicklink** (also available in the row’s context menu). The URL uses the project ID and remains valid after **Rename Project…**. Direct start and stop do not open the journal. A malformed or unknown project ID opens the picker with an error and leaves the current timer untouched.

`timely://start-recent` resumes the project with the latest session start time. If a timer is already running, it keeps its original start time. With no recorded sessions, it opens the project picker. `timely://stop` does nothing when no timer is running.

In Raycast, run **Create Quicklink**, paste the URL into **Link**, give it a name, and save. To assign a hotkey, highlight the Quicklink in Raycast, press `⌘K`, then choose **Configure Command → Set Hotkey**. The same links can be exercised on macOS with `open 'timely://start'` (or the desired route).

## Capture the main window

Select the Timely scheme and My Mac, then run `TimelyUITests/testCaptureMainWindow()` in Xcode’s Test navigator. The test launches Timely and saves a “Timely Main Window” screenshot in the test result; open it in the report navigator to inspect it. To export attachments from a result bundle, run `xcrun xcresulttool export attachments --path <result.xcresult> --output-path <directory>`.

The test uses the normal local ledger and does not start or stop a timer. It brings Timely forward, but macOS window screenshots can include overlapping windows; check the image before sharing it.

## Verify on macOS

1. With the stopwatch idle, open the picker. Use typing and Return to start an existing project. Switch by typing a new name with no matches and pressing Return. Confirm only one project is active.
2. Start Studio, then launch the copied Research link in Raycast. Verify Studio’s stop equals Research’s start and that the menu bar shows only elapsed time. Quit and reopen: Research should still be active from the same start time.
3. Edit a completed session to 23:45–00:15 across two local dates. Verify 15 minutes on each date in By Day and 30 minutes in All Time (using a project with no other completed time).
4. Use the keyboard to enter a summary, select a session, and edit its dates or project. An earlier stop must not save. After saving a valid edit, check both totals and navigate back to the original row if it still exists.
5. Rename a project and run its previously copied link. Check the menu bar timer and its VoiceOver label while idle and tracking, plus dark appearance and Reduce Transparency.

Data is stored locally at `~/Library/Application Support/Timely/ledger.json`. Every change is validated and atomically replaces the previous snapshot before it is published to the app. An unreadable or corrupt store is not silently replaced. Previous App Group data is not automatically migrated.

References: [macOS design](https://developer.apple.com/design/human-interface-guidelines/designing-for-macos), [materials](https://developer.apple.com/design/human-interface-guidelines/materials), [WidgetKit dynamic dates](https://developer.apple.com/documentation/widgetkit/displaying-dynamic-dates), [Raycast Quicklinks](https://manual.raycast.com/quicklinks).
