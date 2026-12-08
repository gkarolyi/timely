import type { Ledger, SessionFields } from "./ledger";

export const appearances = ["System", "Light", "Dark"] as const;
export type Appearance = typeof appearances[number];
export const palette = ["007AFF", "5856D6", "AF52DE", "FF2D55", "FF9500", "34C759", "5AC8FA", "8E8E93"];
export interface Preferences { appearance: Appearance; accent: string; floating: boolean }
export const defaultPreferences: Preferences = { appearance: "System", accent: palette[0], floating: false };
export const quicklink = (id: string) => `timely://start?project=${id}`;

export type Surface = "journal" | "menu" | "floating";
export type Mode = "overview" | "day" | "project";
export type Intent =
  | { type: "picker"; error?: string }
  | { type: "mode"; mode: Mode }
  | { type: "toggle" | "back" | "edit" | "rename" | "copy" | "import" | "export" | "settings" };

export type Action =
  | { type: "start"; id: string }
  | { type: "stop" }
  | { type: "create"; name: string; start: boolean; color?: string }
  | { type: "project"; id: string; name: string; color?: string }
  | { type: "note"; id: string; note: string }
  | { type: "session"; fields: SessionFields; id?: string }
  | { type: "delete"; id: string }
  | { type: "preferences"; patch: Partial<Preferences> }
  | { type: "import"; csv: string };

export interface Snapshot {
  ledger: Ledger;
  revision: number;
  preferences: Preferences;
  loadError?: string;
}
export interface Boot { snapshot: Snapshot; surface: Surface; now?: number; intent?: Intent }
export type Result = { ok: true; snapshot: Snapshot; count?: number } | { ok: false; error: string };

export interface Bridge {
  boot(): Promise<Boot>;
  dispatch(action: Action): Promise<Result>;
  show(surface: Surface, intent?: Intent): Promise<void>;
  dismiss(): Promise<void>;
  copy(text: string): Promise<void>;
  importFile(): Promise<{ csv: string } | undefined>;
  exportFile(): Promise<void>;
  listen(change: (snapshot: Snapshot) => void, intent: (intent: Intent) => void): () => void;
}
