import { afterEach, expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { activeSession, emptyLedger, errors, matchingProjects, recentProjects } from "../../src/core/ledger";
import { parseQuicklink, TimelyService } from "../../src/core/service";
import { quicklink } from "../../src/core/protocol";
import { decodeLedger, LedgerStore } from "../../src/core/store";
import { fixtureLedger, fixtureNow, researchID, studioID } from "../../scripts/fixtures";

const directories: string[] = [];
function pathFor(name = "ledger.json") {
  const directory = mkdtempSync(join(tmpdir(), "timely-test-"));
  directories.push(directory);
  return join(directory, name);
}
afterEach(() => {
  for (const directory of directories.splice(0)) rmSync(directory, { recursive: true });
});

test("switches atomically, resumes on relaunch and ignores repeated starts and stops", () => {
  let now = fixtureNow;
  const file = pathFor();
  let store = new LedgerStore(emptyLedger(), file);
  const updates: number[] = [];
  let service = new TimelyService(store, () => now, undefined, state => updates.push(state.revision));
  expect(service.dispatch({ type: "create", name: " Studio ", start: true }).ok).toBe(true);
  const first = activeSession(store.ledger)!;
  now += 1000;
  service.dispatch({ type: "start", id: first.projectID });
  expect(activeSession(store.ledger)).toEqual(first);
  expect(updates).toEqual([1]);
  expect(service.dispatch({ type: "create", name: "Research", start: true }).ok).toBe(true);
  const [stopped, started] = store.ledger.sessions;
  expect(stopped.stop).toBe(started.start);
  expect(store.ledger.projects[0].name).toBe("Studio");
  expect(updates).toEqual([1, 2]);
  store = new LedgerStore(emptyLedger(), file);
  expect(activeSession(store.ledger)).toEqual(started);
  service = new TimelyService(store, () => now);
  now += 1000;
  expect(service.dispatch({ type: "stop" }).ok).toBe(true);
  expect(service.dispatch({ type: "stop" })).toMatchObject({ ok: true, snapshot: { revision: 1 } });
});

test("failed writes and backward-clock switches never publish a candidate", () => {
  const file = pathFor();
  const store = new LedgerStore(emptyLedger(), file);
  mkdirSync(file);
  const service = new TimelyService(store, () => fixtureNow);
  expect(service.dispatch({ type: "create", name: "Studio", start: true }).ok).toBe(false);
  expect(service.snapshot()).toMatchObject({ ledger: emptyLedger(), revision: 0 });

  const original = fixtureLedger("active");
  const backwards = new TimelyService(new LedgerStore(original), () => fixtureNow - 86400000);
  expect(backwards.dispatch({ type: "create", name: "Other", start: true })).toEqual({ ok: false, error: errors.range });
  expect(backwards.snapshot().ledger).toEqual(original);
});

test("opens the original Foundation ledger and preserves old links, precise timestamps and metadata", () => {
  const file = pathFor();
  writeFileSync(file, JSON.stringify({
    version: 1,
    projects: [{ id: studioID.toUpperCase(), name: "Studio", colorHex: "AF52DE" }],
    sessions: [{ id: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE", projectID: studioID, start: 1.2345, note: "Active" }],
  }));
  const store = new LedgerStore(emptyLedger(), file);
  const service = new TimelyService(store, () => Date.UTC(2001, 0, 1) + 2000);
  expect(activeSession(store.ledger)?.start).toBe(Date.UTC(2001, 0, 1) + 1234.5);
  expect(service.follow(quicklink(studioID.toUpperCase()))).toBeUndefined();
  expect(service.snapshot().revision).toBe(0);
  service.dispatch({ type: "stop" });
  expect(decodeLedger(readFileSync(file, "utf8"))).toEqual(store.ledger);
  expect(JSON.parse(readFileSync(file, "utf8")).sessions[0]).toMatchObject({ stop: 2, note: "Active" });
});

test.each([
  "{",
  JSON.stringify({ ...emptyLedger(), version: 12 }),
  JSON.stringify({ ...emptyLedger(), projects: [{ id: studioID, name: " " }] }),
  JSON.stringify({ ...emptyLedger(), sessions: [{ id: studioID, projectID: researchID, start: 0 }] }),
  JSON.stringify({ ...emptyLedger(), projects: [
    { id: studioID, name: "Studio" }, { id: researchID, name: "studio" },
  ] }),
  JSON.stringify({ ...emptyLedger(), projects: [{ id: studioID, name: "Studio" }], sessions: [
    { id: studioID, projectID: studioID, start: 0 }, { id: researchID, projectID: studioID, start: 1 },
  ] }),
])("a corrupt ledger is reported and never overwritten (%s)", text => {
  const file = pathFor();
  writeFileSync(file, text);
  const store = new LedgerStore(emptyLedger(), file);
  expect(store.loadError).toMatch(/data file is invalid/);
  expect(new TimelyService(store).dispatch({ type: "create", name: "Studio", start: true }).ok).toBe(false);
  expect(readFileSync(file, "utf8")).toBe(text);
});

test("picker ranks exact and prefix before compact subsequences and guards Unicode duplicates", () => {
  const store = new LedgerStore();
  const service = new TimelyService(store, () => fixtureNow);
  for (const name of ["ABC", "A long B", "zAB", "AB", "a-b", "Straße", "Café"]) {
    expect(service.dispatch({ type: "create", name, start: false }).ok).toBe(true);
  }
  expect(matchingProjects(store.ledger, " AB ").map(project => project.name)).toEqual(["AB", "ABC", "zAB", "a-b", "A long B"]);
  expect(service.dispatch({ type: "create", name: " STRASSE ", start: false })).toEqual({ ok: false, error: errors.duplicate });
  expect(service.dispatch({ type: "create", name: "Cafe\u0301", start: false }).ok).toBe(false);
  expect(service.dispatch({ type: "create", name: " \n", start: true }).ok).toBe(false);
  expect(recentProjects(store.ledger)).toEqual([]);
});

test("manual edits preserve timer identity; active sessions cannot be moved or deleted", () => {
  const service = new TimelyService(new LedgerStore(fixtureLedger("active")), () => fixtureNow);
  const active = activeSession(service.snapshot().ledger)!;
  expect(service.dispatch({ type: "note", id: active.id, note: " New note " }).ok).toBe(true);
  expect(activeSession(service.snapshot().ledger)?.note).toBe("New note");
  expect(service.dispatch({ type: "delete", id: active.id }).ok).toBe(false);
  const fields = { projectID: researchID, start: fixtureNow, stop: fixtureNow, note: "Manual" };
  expect(service.dispatch({ type: "session", id: active.id, fields }).ok).toBe(false);
  expect(service.dispatch({ type: "session", fields: { ...fields, start: NaN } }).ok).toBe(false);
  expect(service.dispatch({ type: "session", fields })).toMatchObject({ ok: true, snapshot: { revision: 2 } });
  const manual = service.snapshot().ledger.sessions.at(-1)!;
  expect(service.dispatch({ type: "session", id: manual.id, fields: { ...fields, projectID: studioID } }).ok).toBe(true);
  expect(service.snapshot().ledger.sessions.at(-1)?.projectID).toBe(studioID);
  expect(service.dispatch({ type: "delete", id: manual.id }).ok).toBe(true);
});

test("Quicklinks resolve by stable IDs, leave an active timer alone on errors and use chronological recency", () => {
  let now = fixtureNow;
  const service = new TimelyService(new LedgerStore(fixtureLedger("active")), () => now);
  const initial = activeSession(service.snapshot().ledger)!;
  expect(service.follow("timely://journal")).toEqual({ open: "journal" });
  expect(service.follow("timely://start")).toEqual({ open: "picker" });
  expect(service.follow("timely://start-recent")).toBeUndefined();
  expect(activeSession(service.snapshot().ledger)).toEqual(initial);
  for (const id of ["bad", "00000000-0000-0000-0000-000000000000", `${studioID}&project=${researchID}`]) {
    expect(service.follow(`timely://start?project=${id}`)).toEqual({ open: "picker", error: errors.project });
    expect(activeSession(service.snapshot().ledger)).toEqual(initial);
  }
  for (const input of ["https://start", "timely://start/path", "timely://start/.", "timely://user@start", "timely://start:0", "timely://unknown"])
    expect(parseQuicklink(input)).toBeUndefined();
  const original = quicklink(researchID);
  service.dispatch({ type: "project", id: researchID, name: "New Name", color: "34C759" });
  expect(service.follow(original)).toBeUndefined();
  expect(activeSession(service.snapshot().ledger)?.projectID).toBe(researchID);
  now += 1000;
  service.follow("timely://stop");
  const first = service.snapshot().ledger.sessions[0];
  service.dispatch({ type: "session", id: first.id, fields: { projectID: studioID, start: now, stop: now } });
  service.follow("timely://start-recent");
  expect(activeSession(service.snapshot().ledger)?.projectID).toBe(studioID);
  expect(new TimelyService(new LedgerStore()).follow("timely://start-recent")).toEqual({ open: "picker" });
});

test("appearance and floating visibility persist independently of the ledger", () => {
  const preferences = pathFor("preferences.json");
  const service = new TimelyService(new LedgerStore(), Date.now, preferences);
  service.dispatch({ type: "preferences", patch: { appearance: "Dark", accent: "AF52DE", floating: true } });
  const reopened = new TimelyService(new LedgerStore(), Date.now, preferences);
  expect(reopened.snapshot().preferences).toEqual({ appearance: "Dark", accent: "AF52DE", floating: true });
  expect(reopened.snapshot().ledger).toEqual(emptyLedger());
});
