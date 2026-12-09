# Timely

Timely is a macOS time tracker. Start or switch projects from the menu bar, then review and correct sessions in the journal. This branch uses TypeScript, Bun, Electrobun, and Preact.

## Run on macOS

Install [Bun](https://bun.sh/) and the macOS Command Line Tools, then run:

```sh
bun install --frozen-lockfile
bun run dev
```

The first desktop run downloads the pinned Electrobun SDK and runtime. `bun run build` produces a local `.app` under `build/`; `bun run electrobun run` launches that build. Set `TIMELY_LEDGER_PATH` to an absolute path to try the desktop app with a separate ledger and preferences.

Timely reads and writes `~/Library/Application Support/Timely/ledger.json`. The original version-1 ledger and project IDs are compatible with this build. Quit the other version of Timely before using the same ledger. Previous App Group data is not migrated. An unreadable or invalid ledger is reported and left intact.

## Workflow

- Open the timer menu from the menu bar stopwatch. Start recent projects directly, stop the timer, or open the project picker. `⌘P` opens the picker; type to find or create a project, use `↑` / `↓` to select, and press Return. Return with an empty picker stops the active timer. Escape cancels.
- Open the journal from the timer menu, the Dock, or `⌘J` (`⌘D` also works). `⌘0` opens Overview, `⌘1` opens By Day, and `⌘2` opens By Project. Navigate rows with the arrow keys and use Return to open them. `⌘[` goes back; `⌘E` edits the focused completed session. `⌘⇧T` starts the most recent project or stops the running timer.
- Only completed sessions count toward journal totals. By Day splits time at each local midnight, including across daylight-saving changes. In a project or day drill-down you see each contributing session’s full start, stop, and duration. Overlapping sessions are counted as recorded. Closing the journal, sleeping, or quitting leaves the current timer running.
- Create and color projects, add manual sessions, and search projects and session descriptions. Edit a session to change its project, timestamps, or description, or delete it. The editor accepts date/time fields and phrases like `7.22pm yesterday`. The active timer’s description can be edited from Overview.
- File → Import CSV and Export CSV use the TimeScribe format and interpret timestamps in local time. Imports skip breaks and exact duplicates; an invalid row or conflicting running session cancels the whole import. Export asks for a destination folder and leaves existing exports intact.
- `⌘⇧F` toggles the always-on-top floating timer. Settings stores the app appearance, accent color, and floating timer visibility.

## Raycast Quicklinks

| Action | Link |
| --- | --- |
| Open the picker | `timely://start` |
| Start the most recently tracked project | `timely://start-recent` |
| Start or switch to a specific project | `timely://start?project=<stable-project-id>` |
| Stop | `timely://stop` |
| Open the journal | `timely://journal` |

Use **Copy Raycast Quicklink** from a project’s actions, context menu, or the Edit menu. Renaming a project leaves its link valid. An invalid or unknown ID opens the picker with an error and leaves the current timer alone. Starting the already active project preserves its original start time. Direct starts and stops do not need the journal open.

Install the built app in `/Applications` or `~/Applications` so Launch Services registers the scheme. Test a link with `open 'timely://start'` or paste it into Raycast’s **Create Quicklink** command. With both builds installed, you can target this build explicitly, e.g. `open -a '/Applications/Timely-dev.app' 'timely://start'`.

## Headless UI iteration

**Neither Playwright nor the capture command opens a native window or takes keyboard focus.** No Xcode, desktop launch, screen recording permission, or personal ledger is needed.

```sh
bun install --frozen-lockfile
bunx playwright install chromium webkit
bun run preview
```

The preview is at `http://127.0.0.1:4317`. It serves the actual renderer and tracking service. Bun reloads the preview when sources change. Use `?fixture=empty`, `?fixture=populated`, or `?fixture=active`; append `&surface=menu` or `&surface=floating` to inspect a smaller surface. To exercise a Quicklink in a browser session, add `&quicklink=<URL-encoded timely:// link>`. The clock is fixed, each tab gets isolated in-memory data, and reloading the tab keeps its changes while the preview server is running.

An agent can render and inspect screenshots without leaving a server running:

```sh
bun run capture --list
bun run capture overview-dark project-picker compact-editor
bun run capture --out artifacts/before
# edit the renderer, then run the same scene(s) into artifacts/after
```

`capture` prints the PNG paths (default `artifacts/screenshots/`); run it without scene names to capture them all. The scene definitions in `scripts/scenes.ts` use Playwright locators and can be extended with real clicks, typing, viewport sizes, and themes. They are shared by the capture command and the visual regression suite.

| Command | Coverage |
| --- | --- |
| `bun test` (or `bun run test`) | Tracking, disk compatibility and rollback, accounting, CSV, dates, and Quicklinks |
| `bun run test:ui --project=chromium --project=webkit` | Headless workflows, including keyboard interaction, edits, search, preferences, timer surfaces, and CSV |
| `bun run test:visual` | Screenshot comparisons against the macOS Chromium baselines |
| `bun run test:visual -g project-picker --update-snapshots` | Update an intentional visual change; inspect the new image before committing |
| `bun run electrobun prepare && bun run typecheck` | Type-check the renderer, core, desktop adapter, and tests against the pinned SDK |

Use `bun run test:ui` to run all projects together on macOS. On other platforms, the workflow projects and `capture` work without the macOS snapshot baselines; run the workflow projects explicitly. Tests start their own loopback server, set the browser locale and timezone, and retain traces, screenshots, and diffs on failure. Open a trace with `bunx playwright show-trace <path-to-trace.zip>` or the HTML report with `bunx playwright show-report`.

Playwright covers the web content, including the menu and floating timer views. OS-level behavior such as launching from the status item, native file dialogs, and Launch Services registration belongs to the Electrobun shell.

See [Design directions](Design/Prototypes/README.md) for the three UI prototypes and their screenshots.
