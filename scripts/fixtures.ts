import { emptyLedger } from "../src/core/ledger";
import type { Ledger } from "../src/core/ledger";

export const fixtureNow = Date.parse("2026-06-10T15:30:00Z");
export const fixtures = ["empty", "populated", "active"] as const;
export type Fixture = typeof fixtures[number];
export const studioID = "10000000-0000-4000-8000-000000000001";
export const researchID = "10000000-0000-4000-8000-000000000002";

export function fixtureLedger(fixture: Fixture): Ledger {
  if (fixture === "empty") return emptyLedger();
  const adminID = "10000000-0000-4000-8000-000000000003";
  const ledger: Ledger = {
    version: 1,
    projects: [
      { id: studioID, name: "Studio website", colorHex: "007AFF" },
      { id: researchID, name: "Research", colorHex: "AF52DE" },
      { id: adminID, name: "Admin & planning", colorHex: "FF9500" },
    ],
    sessions: [
      { projectID: studioID, start: "2026-06-08T09:00Z", stop: "2026-06-08T09:36Z", note: "Project kickoff" },
      { projectID: studioID, start: "2026-06-09T14:10Z", stop: "2026-06-09T15:42Z", note: "Homepage wireframes" },
      { projectID: adminID, start: "2026-06-10T07:30Z", stop: "2026-06-10T08:00Z", note: "Email & invoices" },
      { projectID: researchID, start: "2026-06-10T08:10Z", stop: "2026-06-10T09:00Z", note: "Moodboard" },
      { projectID: studioID, start: "2026-06-10T11:30Z", stop: "2026-06-10T13:23:24Z", note: "Responsive layouts" },
    ].map(({ start, stop, ...session }, index) => ({
      ...session, id: `20000000-0000-4000-8000-00000000000${index}`, start: Date.parse(start), stop: Date.parse(stop),
    })),
  };
  if (fixture === "active") ledger.sessions.push({
    projectID: studioID, id: "20000000-0000-4000-8000-000000000009",
    start: Date.parse("2026-06-10T14:05:24Z"), note: "Homepage explorations",
  });
  return ledger;
}
