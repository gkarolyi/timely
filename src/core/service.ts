import { exportCSV, importCSV } from "./csv";
import {
  createProject, deleteSession, errors, isID, recentProjectID, saveSession, startTimer, stopTimer, updateNote, updateProject,
} from "./ledger";
import { appearances, defaultPreferences } from "./protocol";
import type { Action, Preferences, Result, Snapshot } from "./protocol";
import { atomicWrite, LedgerStore, readOptional } from "./store";

export function parseQuicklink(input: string) {
  // Inspect the authority too: URL normalizes away empty credentials/ports and dot segments.
  const match = /^timely:\/\/(start|start-recent|stop|journal)\/?(?=[?#]|$)/i.exec(input);
  if (!match) return;
  const route = match[1].toLowerCase();
  if (route === "journal" || route === "stop" || route === "start-recent") return { type: route } as const;
  const ids = new URL(input).searchParams.getAll("project");
  if (!ids.length) return { type: "picker" } as const;
  return ids.length === 1 && isID(ids[0]) ? { type: "start", id: ids[0] } as const : { type: "invalid" } as const;
}

function color(value: unknown): value is string {
  return typeof value === "string" && /^[\da-f]{6}$/i.test(value);
}

function preferencesFrom(input: Partial<Preferences>, base: Preferences): Preferences {
  return {
    appearance: input.appearance && appearances.includes(input.appearance) ? input.appearance : base.appearance,
    accent: color(input.accent) ? input.accent : base.accent,
    floating: typeof input.floating === "boolean" ? input.floating : base.floating,
  };
}

export class TimelyService {
  private preferences = defaultPreferences;
  private revision = 0;

  constructor(private readonly store: LedgerStore, private readonly clock = Date.now,
    private readonly preferencesPath?: string, private readonly changed?: (snapshot: Snapshot) => void) {
    if (!preferencesPath) return;
    try {
      this.preferences = preferencesFrom(JSON.parse(readOptional(preferencesPath) ?? "{}"), defaultPreferences);
    } catch (error) {
      console.error("Could not load Timely preferences:", error);
    }
  }

  snapshot(): Snapshot {
    return { ledger: this.store.ledger, revision: this.revision, preferences: this.preferences, loadError: this.store.loadError };
  }

  dispatch(action: Action): Result {
    let count: number | undefined;
    let changed: boolean;
    try {
      const now = this.clock();
      if (action.type === "preferences") {
        const candidate = preferencesFrom(action.patch, this.preferences);
        changed = JSON.stringify(candidate) !== JSON.stringify(this.preferences);
        if (changed) {
          if (this.preferencesPath) atomicWrite(this.preferencesPath, JSON.stringify(candidate));
          this.preferences = candidate;
        }
      } else {
        changed = this.store.commit(ledger => {
          switch (action.type) {
            case "start": startTimer(ledger, action.id, now); break;
            case "stop": stopTimer(ledger, now); break;
            case "create": {
              const project = createProject(ledger, action.name, color(action.color) ? action.color : undefined);
              if (action.start) startTimer(ledger, project.id, now);
              break;
            }
            case "project": updateProject(ledger, action.id, action.name, color(action.color) ? action.color : undefined); break;
            case "note": updateNote(ledger, action.id, action.note); break;
            case "session": saveSession(ledger, action.fields, action.id); break;
            case "delete": deleteSession(ledger, action.id); break;
            case "import": count = importCSV(ledger, action.csv); break;
          }
        });
      }
    } catch (error) {
      return { ok: false, error: (error as Error).message };
    }
    if (changed) {
      this.revision++;
      try { this.changed?.(this.snapshot()); }
      catch (error) { console.error("Could not refresh a Timely window:", error); }
    }
    return { ok: true, snapshot: this.snapshot(), count };
  }

  follow(input: string): { open: "journal" | "picker"; error?: string } | undefined {
    const route = parseQuicklink(input);
    if (!route) return;
    if (route.type === "journal") return { open: "journal" };
    if (route.type === "picker") return { open: "picker" };
    if (route.type === "invalid") return { open: "picker", error: errors.project };
    const id = route.type === "start" ? route.id : recentProjectID(this.store.ledger);
    if (route.type !== "stop" && !id) return { open: "picker" };
    const result = this.dispatch(route.type === "stop" ? { type: "stop" } : { type: "start", id: id! });
    if (!result.ok) return { open: "picker", error: result.error };
  }

  export() {
    if (this.store.loadError) throw new Error(this.store.loadError);
    return exportCSV(this.store.ledger);
  }
}
