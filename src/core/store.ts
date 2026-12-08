import { mkdirSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { dirname } from "node:path";
import { emptyLedger, errors, isID, isTimestamp, nameKey } from "./ledger";
import type { Ledger } from "./ledger";

const referenceDate = Date.UTC(2001, 0, 1);
const toDiskDate = (date: number) => (date - referenceDate) / 1000;
const fromDiskDate = (date: unknown) => typeof date === "number" ? date * 1000 + referenceDate : NaN;
const object = (value: unknown): value is Record<string, unknown> =>
  value != null && typeof value === "object" && !Array.isArray(value);

export function validateLedger(ledger: Ledger) {
  const ids = new Set(ledger.projects.map(project => project.id));
  const names = new Set(ledger.projects.map(project => nameKey(project.name)));
  if (ids.size !== ledger.projects.length || names.size !== ledger.projects.length ||
      ledger.projects.some(project => !project.name || project.name !== project.name.trim()) ||
      new Set(ledger.sessions.map(session => session.id)).size !== ledger.sessions.length ||
      ledger.sessions.filter(session => session.stop == null).length > 1 ||
      ledger.sessions.some(({ projectID, start, stop }) => !ids.has(projectID) || !isTimestamp(start) ||
        (stop != null && (!isTimestamp(stop) || stop < start)))) {
    throw new Error(errors.store);
  }
}

export function decodeLedger(text: string): Ledger {
  let data: unknown;
  try { data = JSON.parse(text); } catch { throw new Error(errors.store); }
  if (!object(data) || data.version !== 1 || !Array.isArray(data.projects) || !Array.isArray(data.sessions)) {
    throw new Error(errors.store);
  }
  const ledger: Ledger = {
    version: 1,
    projects: data.projects.map((item: unknown) => {
      if (!object(item) || !isID(item.id) || typeof item.name !== "string" ||
          (item.colorHex != null && typeof item.colorHex !== "string")) throw new Error(errors.store);
      return { id: item.id.toLowerCase(), name: item.name, colorHex: item.colorHex ?? undefined };
    }),
    sessions: data.sessions.map((item: unknown) => {
      if (!object(item) || !isID(item.id) || !isID(item.projectID) ||
          (item.note != null && typeof item.note !== "string")) throw new Error(errors.store);
      return {
        id: item.id.toLowerCase(), projectID: item.projectID.toLowerCase(),
        start: fromDiskDate(item.start), stop: item.stop == null ? undefined : fromDiskDate(item.stop),
        note: item.note ?? undefined,
      };
    }),
  };
  validateLedger(ledger);
  return ledger;
}

export function encodeLedger(ledger: Ledger) {
  return JSON.stringify({
    ...ledger,
    sessions: ledger.sessions.map(({ start, stop, ...session }) => ({
      ...session, start: toDiskDate(start), stop: stop == null ? undefined : toDiskDate(stop),
    })),
  });
}

export function atomicWrite(path: string, text: string) {
  mkdirSync(dirname(path), { recursive: true });
  const temporary = `${path}.${crypto.randomUUID()}.tmp`;
  try {
    writeFileSync(temporary, text, { flag: "wx", mode: 0o600, flush: true });
    renameSync(temporary, path);
  } finally {
    rmSync(temporary, { force: true });
  }
}

export function readOptional(path: string) {
  try {
    return readFileSync(path, "utf8");
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code !== "ENOENT") throw error;
  }
}

export class LedgerStore {
  #ledger: Ledger;
  readonly loadError?: string;

  constructor(initial: Ledger = emptyLedger(), private readonly path?: string) {
    this.#ledger = structuredClone(initial);
    if (!path) return;
    try {
      const text = readOptional(path);
      if (text != null) this.#ledger = decodeLedger(text);
    } catch (error) {
      this.loadError = (error as Error).message;
    }
  }

  get ledger() { return this.#ledger; }

  commit(change: (ledger: Ledger) => void) {
    if (this.loadError) throw new Error(this.loadError);
    const candidate = structuredClone(this.#ledger);
    change(candidate);
    validateLedger(candidate);
    const encoded = encodeLedger(candidate);
    if (encoded === encodeLedger(this.#ledger)) return false;
    if (this.path) atomicWrite(this.path, encoded);
    this.#ledger = candidate;
    return true;
  }
}
