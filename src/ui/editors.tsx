/** @jsxImportSource preact */
import { useState } from "preact/hooks";
import { elapsedLabel, projectFor, recentProjectID } from "../core/ledger";
import type { Ledger, Project, Session } from "../core/ledger";
import { appearances, palette } from "../core/protocol";
import type { Action, Appearance, Preferences } from "../core/protocol";
import { inputDate, naturalDate, parseInputDate, timestampLabel } from "./dates";

interface Operations {
  run(action: Action): Promise<void>;
  close(): void;
}

export function ProjectEditor({ project, run, close, created }: Operations & { project?: Project; created?: () => void }) {
  const [name, setName] = useState(project?.name ?? "");
  const [color, setColor] = useState(project?.colorHex ?? palette[0]);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  return <form onSubmit={async event => {
    event.preventDefault();
    if (busy) return;
    setBusy(true);
    try {
      await run(project ? { type: "project", id: project.id, name, color } : { type: "create", name, color, start: false });
      if (created) created();
      else close();
    } catch (error) { setError((error as Error).message); }
    finally { setBusy(false); }
  }}>
    <h2 id="dialog-title">{project ? "Rename Project" : "New Project"}</h2>
    <label>Project name<input autoFocus required value={name} onInput={event => setName(event.currentTarget.value)}/></label>
    <label>Project color<input type="color" value={`#${color}`} onInput={event => setColor(event.currentTarget.value.slice(1))}/></label>
    {error && <p role="alert" class="error">{error}</p>}
    <footer><button type="button" onClick={close}>Cancel</button>
      <button class="primary" disabled={busy || !name.trim()}>{project ? "Save" : "Create Project"}</button></footer>
  </form>;
}

function DateFields({ label, initial, now, change }: { label: string; initial: number; now: number; change(value: number): void }) {
  const [date, setDate] = useState(inputDate(initial));
  const [phrase, setPhrase] = useState("");
  const [resolved, setResolved] = useState(initial);
  return <div class="date-fields">
    <label>{label}<input type="datetime-local" step="1" value={date} onInput={event => {
      const value = event.currentTarget.value;
      setDate(value); setPhrase(""); setResolved(parseInputDate(value)); change(parseInputDate(value));
    }}/></label>
    <input aria-label={`${label} natural language date and time`} placeholder="e.g. 7.22pm today" value={phrase} onInput={event => {
      const value = event.currentTarget.value;
      setPhrase(value);
      const time = naturalDate(value, parseInputDate(date), now);
      setResolved(time); change(time);
    }}/>
    {phrase.trim() && <small>{Number.isFinite(resolved) ? timestampLabel(resolved) : "Enter a complete date and time, or a time on the selected date."}</small>}
  </div>;
}

export function SessionEditor({ ledger, session, now, run, close, newProject, preferredProject }: Operations & {
  ledger: Ledger; session?: Session; now: number; newProject(): void; preferredProject?: string;
}) {
  const [id, setID] = useState(session?.projectID ?? projectFor(ledger, preferredProject)?.id ??
    recentProjectID(ledger) ?? ledger.projects[0]?.id ?? "");
  const [note, setNote] = useState(session?.note ?? "");
  const [start, setStart] = useState(session?.start ?? Math.floor((now - 3600000) / 1000) * 1000);
  const [stop, setStop] = useState(session?.stop ?? Math.floor(now / 1000) * 1000);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const badRange = stop < start;
  const valid = id && Number.isFinite(start) && Number.isFinite(stop) && !badRange;

  async function save(action: Action) {
    if (busy) return;
    setBusy(true);
    try { await run(action); close(); }
    catch (error) { setError((error as Error).message); }
    finally { setBusy(false); }
  }

  return <form onSubmit={event => {
    event.preventDefault();
    if (valid) void save({ type: "session", id: session?.id, fields: { projectID: id, start, stop, note } });
  }}>
    <h2 id="dialog-title">{session ? "Edit Session" : "New Session"}</h2>
    {ledger.projects.length ? <>
      <label>Project<select value={id} onChange={event => setID(event.currentTarget.value)}>
        {ledger.projects.map(project => <option value={project.id} key={project.id}>{project.name}</option>)}
      </select></label>
      <label>Session description<input autoFocus value={note} onInput={event => setNote(event.currentTarget.value)}/></label>
      <div class="date-grid">
        <DateFields label="Start" now={now} initial={start} change={setStart}/>
        <DateFields label="End" now={now} initial={stop} change={setStop}/>
      </div>
      <p class="muted">Duration <strong class="time">{valid ? elapsedLabel(stop - start) : "—"}</strong></p>
    </> : <p>Create a project before adding a session.</p>}
    {(error || badRange) && <p role="alert" class="error">{badRange ? "Stop time can’t be earlier than start time." : error}</p>}
    <footer>
      {session && <button type="button" class="danger" disabled={busy} onClick={() => void save({ type: "delete", id: session.id })}>Delete Session</button>}
      <button type="button" onClick={close}>Cancel</button>
      {ledger.projects.length
        ? <button class="primary" disabled={!valid || busy}>{session ? "Save" : "Add Session"}</button>
        : <button type="button" class="primary" onClick={newProject}>New Project…</button>}
    </footer>
  </form>;
}

export function NoteEditor({ session, run, close }: Operations & { session: Session }) {
  const [note, setNote] = useState(session.note ?? "");
  const [error, setError] = useState("");
  return <form onSubmit={async event => {
    event.preventDefault();
    try { await run({ type: "note", id: session.id, note }); close(); }
    catch (error) { setError((error as Error).message); }
  }}>
    <h2 id="dialog-title">Edit description</h2>
    <label>Session description<input autoFocus value={note} onInput={event => setNote(event.currentTarget.value)}/></label>
    {error && <p role="alert" class="error">{error}</p>}
    <footer><button type="button" onClick={close}>Cancel</button><button class="primary">Save</button></footer>
  </form>;
}

export function Settings({ preferences, run, close }: Operations & { preferences: Preferences }) {
  const [error, setError] = useState("");
  function update(patch: Partial<Preferences>) {
    void run({ type: "preferences", patch }).catch(error => setError(error.message));
  }
  return <section>
    <h2 id="dialog-title">Settings</h2>
    <label>Appearance<select value={preferences.appearance} onChange={event => update({ appearance: event.currentTarget.value as Appearance })}>
      {appearances.map(appearance => <option key={appearance}>{appearance}</option>)}
    </select></label>
    <label>Accent color<select value={preferences.accent} onChange={event => update({ accent: event.currentTarget.value })}>
      {palette.map((color, index) => <option value={color} key={color}>
        {["Blue", "Indigo", "Purple", "Pink", "Orange", "Green", "Sky", "Gray"][index]}
      </option>)}
    </select></label>
    <label class="check"><input type="checkbox" checked={preferences.floating}
      onChange={event => update({ floating: event.currentTarget.checked })}/> Show Floating Timer</label>
    {error && <p role="alert" class="error">{error}</p>}
    <footer><button onClick={close}>Done</button></footer>
  </section>;
}
