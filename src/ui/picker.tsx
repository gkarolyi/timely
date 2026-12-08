/** @jsxImportSource preact */
import { useState } from "preact/hooks";
import { activeSession, elapsedLabel, exactMatch, matchingProjects, projectFor, recentProjects } from "../core/ledger";
import type { Ledger } from "../core/ledger";
import type { Action } from "../core/protocol";

interface Props {
  ledger: Ledger;
  now: number;
  error?: string;
  run(action: Action): Promise<void>;
  close(): void;
}

export function Picker({ ledger, now, error, run, close }: Props) {
  const [query, setQuery] = useState("");
  const [index, setIndex] = useState(0);
  const [failure, setFailure] = useState(error);
  const [busy, setBusy] = useState(false);
  const active = activeSession(ledger);
  const trimmed = query.trim();
  const projects = trimmed ? matchingProjects(ledger, query).filter(project => project.id !== active?.projectID) : recentProjects(ledger);
  const choices: { title: string; action: Action }[] = projects.map(project => ({
    title: project.name, action: { type: "start", id: project.id },
  }));
  if (trimmed && !exactMatch(ledger, query)) choices.push({ title: `Create “${trimmed}” and Start`, action: { type: "create", name: trimmed, start: true } });
  if (!trimmed && active) choices.unshift({ title: "Stop Tracking", action: { type: "stop" } });
  const selected = Math.min(index, Math.max(0, choices.length - 1));

  async function choose(action?: Action) {
    if (!action || busy) return;
    setBusy(true);
    setFailure(undefined);
    try {
      await run(action);
      close();
    } catch (error) {
      setFailure((error as Error).message);
    } finally {
      setBusy(false);
    }
  }

  return <section class="picker">
    <div class="row">
      <h2 id="dialog-title">Choose a project</h2>
      {active && trimmed && <button disabled={busy} onClick={() => void choose({ type: "stop" })}>Stop</button>}
    </div>
    {active && <p class="muted">{projectFor(ledger, active.projectID)?.name} · {elapsedLabel(now - active.start)}</p>}
    <input type="search" autoFocus aria-label="Find or create a project" placeholder="Find or create a project"
      role="combobox" list={undefined} aria-expanded="true" aria-controls="picker-results" aria-autocomplete="list"
      aria-activedescendant={choices.length ? `picker-option-${selected}` : undefined} value={query}
      onInput={event => { setQuery(event.currentTarget.value); setIndex(0); }}
      onKeyDown={event => {
        if (event.isComposing) return;
        if (event.key === "Enter") { event.preventDefault(); void choose(choices[selected]?.action); }
        if (event.key === "ArrowDown" || event.key === "ArrowUp") {
          event.preventDefault();
          const next = Math.max(0, Math.min(choices.length - 1, selected + (event.key === "ArrowDown" ? 1 : -1)));
          setIndex(next);
          document.getElementById(`picker-option-${next}`)?.scrollIntoView({ block: "nearest" });
        }
      }}/>
    {failure && <p class="error" role="alert">{failure}</p>}
    <div role="listbox" id="picker-results" aria-label="Projects" class="picker-results">
      {choices.map(({ action, title }, position) => <button role="option" type="button" id={`picker-option-${position}`} tabIndex={-1}
        aria-selected={position === selected} key={title} disabled={busy} onClick={() => void choose(action)}>{title}</button>)}
    </div>
    {!choices.length && <p class="muted">{trimmed ? "No other matching projects." : "Type a name to find or create a project."}</p>}
    <footer><button onClick={close}>Cancel</button></footer>
  </section>;
}
