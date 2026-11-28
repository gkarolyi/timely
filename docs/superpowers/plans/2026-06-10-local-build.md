# Account-free Local Build Implementation Plan

**Goal:** Build Timely for personal use without an Apple account or widget.

**Architecture:** Keep TimelyCore and the app; exclude the widget from the generated project. Resolve the ledger under user Application Support and use ad-hoc signing without entitlements or a team. Keep widget source for future work; do not migrate existing data implicitly.

**Tech Stack:** Swift, SwiftPM, XcodeGen, Xcode.

- Add a regression test for `LedgerFile.localURL()` resolving to user Application Support plus `Timely/ledger.json`; run it before implementing.
- Implement that resolver in `Sources/TimelyCore/Tracking.swift`, call it from `App/AppModel.swift`, and remove widget reloads from the app.
- Update `project.yml` to contain only the application target, manual signing with identity `-`, empty development team, and no App Group entitlement. Remove App Group configuration from `Config/Timely.xcconfig`.
- Update README setup, storage documentation, and manual checks to describe the account-free app-only build.
- Run `swift test`, regenerate the Xcode project, build with `xcodebuild`, and inspect the resulting signature and bundle for absence of an embedded extension.
