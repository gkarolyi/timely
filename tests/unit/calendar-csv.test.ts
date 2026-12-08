import { expect, test } from "bun:test";
import { completedSessions, dayInterval, durationIn, summaries, weekInterval } from "../../src/core/calendar";
import { csvHeader } from "../../src/core/csv";
import { activeSession, createProject, elapsedLabel, emptyLedger, saveSession, startTimer } from "../../src/core/ledger";
import { TimelyService } from "../../src/core/service";
import { LedgerStore } from "../../src/core/store";
import { naturalDate, parseInputDate } from "../../src/ui/dates";

const hour = 3600000;

test("daily accounting clips midnight crossings, counts overlaps and keeps full drill-down durations", () => {
  const ledger = emptyLedger();
  const { id: projectID } = createProject(ledger, "Studio");
  createProject(ledger, "Idle");
  const before = +new Date(2026, 5, 9, 23, 45);
  const midnight = +new Date(2026, 5, 10);
  saveSession(ledger, { projectID, start: before, stop: midnight + 0.25 * hour });
  saveSession(ledger, { projectID, start: midnight - 0.25 * hour, stop: midnight });
  saveSession(ledger, { projectID, start: midnight, stop: midnight });
  startTimer(ledger, projectID, midnight);
  const [later, earlier] = summaries(ledger, true);
  expect(later.duration).toBe(0.25 * hour);
  expect(earlier.duration).toBe(0.5 * hour);
  expect(completedSessions(ledger, later).map(session => session.stop! - session.start)).toEqual([0, 0.5 * hour]);
  expect(summaries(ledger, false).map(row => [row.name, row.duration])).toEqual([["Studio", 0.75 * hour], ["Idle", 0]]);
  expect(durationIn(ledger.sessions, undefined, midnight + hour)).toBe(1.75 * hour);
});

test("calendar day and week boundaries respect both DST transitions", () => {
  const original = process.env.TZ;
  process.env.TZ = "America/New_York";
  try {
    const spring = +new Date(2026, 2, 8, 12);
    const fall = +new Date(2026, 10, 1, 12);
    const ledger = emptyLedger();
    const { id: projectID } = createProject(ledger, "DST");
    for (const time of [spring, fall]) {
      const day = dayInterval(time);
      saveSession(ledger, { projectID, start: day.start, stop: day.end });
      expect(new Date(weekInterval(time).start).getDay()).toBe(1);
    }
    expect(summaries(ledger, true).map(row => row.duration / hour)).toEqual([25, 23]);
    expect(parseInputDate("2026-03-08T02:30")).toBeNaN();
  } finally {
    if (original == null) delete process.env.TZ;
    else process.env.TZ = original;
  }
});

test("fractional durations are summed before formatting", () => {
  const ledger = emptyLedger();
  const { id: projectID } = createProject(ledger, "Studio");
  saveSession(ledger, { projectID, start: 0, stop: 600 });
  saveSession(ledger, { projectID, start: 1000, stop: 1600 });
  expect(elapsedLabel(summaries(ledger, false)[0].duration)).toBe("00:00:01");
  expect(elapsedLabel(372340000)).toBe("103:25:40");
});

const quoted = (row: string[]) => row.map(field => `"${field.replaceAll('"', '""')}"`).join(",");
const row = (type: string, name: string, start: string, end: string, note = "") =>
  [type, note, "", name, "", "10/06/2026", start, end ? "10/06/2026" : "", end, "", "55", "", "USD", ""];
const csv = (...rows: string[][]) => [csvHeader, ...rows].map(quoted).join("\r\n") + "\r\n";

test("TimeScribe handles BOM, commas, quotes, multiline notes, running rows, breaks and duplicates", () => {
  const input = "\ufeff" + csv(
    row("work", " Studio ", "09:00:00", "09:15:00", 'Interview, "round one"\nFollow up'),
    row("work", "studio", "10:00:00", "", "Running"),
    row("break", "Not a project", "09:15:00", "09:30:00"),
    row("work", "", "11:00:00", "12:00:00"),
  );
  const service = new TimelyService(new LedgerStore());
  expect(service.dispatch({ type: "import", csv: input })).toMatchObject({ ok: true, count: 3 });
  expect(service.dispatch({ type: "import", csv: input })).toMatchObject({ ok: true, count: 0, snapshot: { revision: 1 } });
  const { ledger } = service.snapshot();
  expect(ledger.projects.map(project => project.name)).toEqual(["Studio", "Unassigned"]);
  expect(activeSession(ledger)?.start).toBe(+new Date(2026, 5, 10, 10));
  expect(ledger.sessions[0].note).toBe('Interview, "round one"\nFollow up');
  const exported = service.export();
  expect(exported).not.toContain('"55"');
  const restored = new TimelyService(new LedgerStore());
  expect(restored.dispatch({ type: "import", csv: exported })).toMatchObject({ ok: true, count: 3 });
  expect(restored.export()).toBe(exported);
});

test("invalid rows and running conflicts roll back every CSV change", () => {
  const service = new TimelyService(new LedgerStore());
  const valid = row("work", "Studio", "09:00:00", "09:15:00");
  const malformed = row("work", "Research", "25:00:00", "10:15:00");
  expect(service.dispatch({ type: "import", csv: csv(valid, malformed) })).toEqual({ ok: false, error: "Check the project or timestamps in CSV row 3." });
  expect(service.dispatch({ type: "import", csv: "wrong,header" })).toEqual({ ok: false, error: "This isn’t a supported TimeScribe CSV file." });
  expect(service.dispatch({ type: "import", csv: csv(valid, row("work", "Studio", "10:00:00", ""), row("work", "Other", "10:00:00", "")) }))
    .toEqual({ ok: false, error: "Stop the current timer before importing a running session." });
  expect(service.snapshot().ledger).toEqual(emptyLedger());
});

test("natural editor accepts complete timestamps and selected-day times, rejecting ranges and fragments", () => {
  const original = +new Date(2026, 5, 8, 10, 2, 3);
  const now = +new Date(2026, 5, 10, 13);
  expect(naturalDate("", original, now)).toBe(original);
  expect(naturalDate("yesterday", original, now)).toBe(+new Date(2026, 5, 9, 10, 2, 3));
  expect(naturalDate("7.22pm", original, now)).toBe(+new Date(2026, 5, 8, 19, 22));
  expect(naturalDate("7.22pm today", original, now)).toBe(+new Date(2026, 5, 10, 19, 22));
  for (const text of ["June 10", "about 7pm", "7pm to 8pm", "garbage"]) expect(naturalDate(text, original, now)).toBeNaN();
  expect(parseInputDate("2026-02-30T11:30")).toBeNaN();
});
