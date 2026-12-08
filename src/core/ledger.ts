import { caseFold } from "unicode-case-folding";

export interface Project {
  id: string;
  name: string;
  colorHex?: string;
}

// In memory, timestamps are Unix milliseconds. The disk codec keeps the
// original version-1 file format and stable IDs used by existing Quicklinks.
export interface Session {
  id: string;
  projectID: string;
  start: number;
  stop?: number;
  note?: string;
}

export interface Ledger {
  version: 1;
  projects: Project[];
  sessions: Session[];
}

export const emptyLedger = (): Ledger => ({ version: 1, projects: [], sessions: [] });
export const nameKey = (text: string) => caseFold(text.trim().normalize("NFC"));
export const isID = (id: unknown): id is string =>
  typeof id === "string" && /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/i.test(id);
export const activeSession = (ledger: Ledger) => ledger.sessions.find(session => session.stop == null);
export const newestFirst = (a: Session, b: Session) => b.start - a.start || a.id.localeCompare(b.id);
export const latestSession = (ledger: Ledger) => ledger.sessions.reduce<Session | undefined>(
  (latest, item) => !latest || newestFirst(item, latest) < 0 ? item : latest, undefined,
);
export const recentProjectID = (ledger: Ledger) => (activeSession(ledger) ?? latestSession(ledger))?.projectID;

export function projectFor(ledger: Ledger, id?: string) {
  return ledger.projects.find(project => project.id === id?.toLowerCase());
}

export function exactMatch(ledger: Ledger, name: string) {
  return ledger.projects.find(project => nameKey(project.name) === nameKey(name));
}

export const errors = {
  name: "Enter a project name.",
  duplicate: "A project with that name already exists.",
  project: "That project couldn’t be found.",
  session: "That completed session couldn’t be found.",
  range: "Stop time can’t be earlier than start time.",
  store: "The Timely data file is invalid or uses an unsupported version.",
};

export function isTimestamp(value: unknown): value is number {
  return typeof value === "number" && Number.isFinite(value) && Math.abs(value) < 8.64e15;
}

export function checkRange(start: number, stop: number) {
  if (!isTimestamp(start) || !isTimestamp(stop)) throw new Error("Enter a valid start and stop time.");
  if (stop < start) throw new Error(errors.range);
}

function checkedName(ledger: Ledger, input: string, excluding?: Project) {
  const name = input.trim();
  if (!name) throw new Error(errors.name);
  const existing = exactMatch(ledger, name);
  if (existing && existing !== excluding) throw new Error(errors.duplicate);
  return name;
}

export function createProject(ledger: Ledger, input: string, colorHex?: string) {
  const project = { id: crypto.randomUUID(), name: checkedName(ledger, input), colorHex };
  ledger.projects.push(project);
  return project;
}

export function stopTimer(ledger: Ledger, now: number) {
  const active = activeSession(ledger);
  if (!active) return;
  checkRange(active.start, now);
  active.stop = now;
}

export function startTimer(ledger: Ledger, id: string, now: number) {
  const project = projectFor(ledger, id);
  if (!project) throw new Error(errors.project);
  if (activeSession(ledger)?.projectID === project.id) return;
  checkRange(now, now);
  stopTimer(ledger, now);
  ledger.sessions.push({ id: crypto.randomUUID(), projectID: project.id, start: now });
}

export function updateProject(ledger: Ledger, id: string, name: string, colorHex?: string) {
  const project = projectFor(ledger, id);
  if (!project) throw new Error(errors.project);
  project.name = checkedName(ledger, name, project);
  if (colorHex !== undefined) project.colorHex = colorHex;
}

export function updateNote(ledger: Ledger, id: string, note: string) {
  const session = ledger.sessions.find(item => item.id === id);
  if (!session) throw new Error(errors.session);
  session.note = note.trim() || undefined;
}

export type SessionFields = Pick<Session, "projectID" | "start" | "note"> & { stop: number };

export function saveSession(ledger: Ledger, fields: SessionFields, id?: string) {
  const project = projectFor(ledger, fields.projectID);
  if (!project) throw new Error(errors.project);
  checkRange(fields.start, fields.stop);
  const values = { ...fields, projectID: project.id, note: fields.note?.trim() || undefined };
  if (id === undefined) {
    ledger.sessions.push({ ...values, id: crypto.randomUUID() });
    return;
  }
  const session = ledger.sessions.find(item => item.id === id && item.stop != null);
  if (!session) throw new Error(errors.session);
  Object.assign(session, values);
}

export function deleteSession(ledger: Ledger, id: string) {
  const index = ledger.sessions.findIndex(session => session.id === id && session.stop != null);
  if (index === -1) throw new Error(errors.session);
  ledger.sessions.splice(index, 1);
}

export function matchingProjects(ledger: Ledger, query: string) {
  const input = nameKey(query);
  if (!input) return [];
  const needle = [...input];
  return ledger.projects.flatMap(project => {
    const name = nameKey(project.name);
    if (name === input) return [{ project, name, rank: 0, span: 0, first: 0 }];
    if (name.startsWith(input)) return [{ project, name, rank: 1, span: [...name].length, first: 0 }];
    let matched = 0;
    let first = 0;
    for (const [index, character] of [...name].entries()) {
      if (character !== needle[matched]) continue;
      if (matched === 0) first = index;
      if (++matched === needle.length) return [{ project, name, rank: 2, span: index - first, first }];
    }
    return [];
  }).sort((a, b) => a.rank - b.rank || a.span - b.span || a.first - b.first ||
    (a.name < b.name ? -1 : Number(a.name > b.name))).map(result => result.project);
}

export function recentProjects(ledger: Ledger) {
  const active = activeSession(ledger);
  const ids = new Set(ledger.sessions.toSorted(newestFirst).map(session => session.projectID));
  if (active) ids.delete(active.projectID);
  return [...ids].map(id => projectFor(ledger, id)!);
}

export function elapsedLabel(duration: number) {
  const seconds = Math.floor(Math.max(0, duration) / 1000);
  return [Math.floor(seconds / 3600), Math.floor(seconds / 60) % 60, seconds % 60]
    .map(part => String(part).padStart(2, "0")).join(":");
}
