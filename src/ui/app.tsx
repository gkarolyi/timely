/** @jsxImportSource preact */
import { render } from "preact";
import { useEffect, useLayoutEffect, useRef, useState } from "preact/hooks";
import { activeSession, elapsedLabel, latestSession, projectFor, recentProjectID, recentProjects } from "../core/ledger";
import type { Project, Session } from "../core/ledger";
import { quicklink } from "../core/protocol";
import type { Action, Boot, Bridge, Intent, Mode, Snapshot } from "../core/protocol";
import { ProjectEditor, SessionEditor, NoteEditor, Settings } from "./editors";
import { Dot, Journal } from "./journal";
import { Picker } from "./picker";

type Modal =
  | { type: "picker"; error?: string; key: number }
  | { type: "project"; project?: Project; returnToSession?: boolean }
  | { type: "session"; session?: Session }
  | { type: "note"; session: Session }
  | { type: "settings" };

export async function mount(bridge: Bridge, preview = false) {
  const root = document.getElementById("app")!;
  try {
    const boot = await bridge.boot();
    root.replaceChildren();
    render(<App boot={boot} bridge={bridge} preview={preview}/>, root);
  } catch (error) {
    root.replaceChildren();
    render(<main><h1>Data Unavailable</h1><p role="alert">{(error as Error).message}</p></main>, root);
  }
}

function App({ boot, bridge, preview }: { boot: Boot; bridge: Bridge; preview: boolean }) {
  const [snapshot, setSnapshot] = useState(boot.snapshot);
  const [now, setNow] = useState(boot.now ?? Date.now());
  const [mode, setMode] = useState<Mode>("overview");
  const [detail, setDetail] = useState<{ projectID: string; day?: number }>();
  const [modal, setModal] = useState<Modal>();
  const [message, setMessage] = useState<{ text: string; error?: boolean }>();
  const [searching, setSearching] = useState(false);
  const [query, setQuery] = useState("");
  const [selection, setSelection] = useState<{ project?: string; session?: string }>({});
  const [sidebar, setSidebar] = useState(false);
  const serial = useRef(0);
  const dialog = useRef<HTMLDialogElement>(null);
  const file = useRef<HTMLInputElement>(null);
  const commands = useRef<(intent: Intent) => void>(() => {});
  const { ledger, preferences, loadError } = snapshot;
  const active = activeSession(ledger);
  const latest = latestSession(ledger);
  const recent = projectFor(ledger, recentProjectID(ledger));
  const activeProject = projectFor(ledger, active?.projectID);
  const runningLabel = elapsedLabel(active ? now - active.start : 0);
  const surface = boot.surface;

  function publish(value: Snapshot) {
    setSnapshot(current => current.revision <= value.revision ? value : current);
  }

  useLayoutEffect(() => {
    const unsubscribe = bridge.listen(publish, intent => commands.current(intent));
    if (boot.intent) commands.current(boot.intent);
    document.documentElement.dataset.surface = surface;
    document.documentElement.dataset.ready = "true";
    return unsubscribe;
  }, []);
  useEffect(() => {
    if (boot.now != null) return;
    const timer = setInterval(() => setNow(Date.now()), 1000);
    return () => clearInterval(timer);
  }, []);
  useLayoutEffect(() => {
    document.documentElement.dataset.appearance = preferences.appearance.toLowerCase();
    document.documentElement.style.setProperty("--accent", `#${preferences.accent}`);
  }, [preferences.appearance, preferences.accent]);

  useLayoutEffect(() => {
    const element = dialog.current!;
    if (modal) {
      if (!element.open) element.showModal();
      (element.querySelector<HTMLElement>("[autofocus]") ?? element.querySelector<HTMLElement>("input, select, button"))?.focus();
    } else if (element.open) {
      element.close();
    }
  }, [modal]);

  async function run(action: Action) {
    const result = await bridge.dispatch(action);
    if (!result.ok) throw new Error(result.error);
    publish(result.snapshot);
    if (result.count != null) setMessage({ text: `Imported ${result.count} work sessions. Breaks and exact duplicates were skipped.` });
  }

  function showError(error: unknown) {
    setMessage({ text: (error as Error).message, error: true });
  }

  function choose(error?: string) {
    if (surface === "floating") {
      void bridge.show("menu", { type: "picker", error }).catch(showError);
      return;
    }
    setModal({ type: "picker", error: error ?? loadError, key: ++serial.current });
  }

  function toggle(id?: string) {
    const target = id ?? recent?.id;
    if (active && (!id || active.projectID === id)) void run({ type: "stop" }).catch(showError);
    else if (target) void run({ type: "start", id: target }).catch(showError);
    else choose();
  }

  function selectMode(mode: Mode) {
    setMode(mode); setDetail(undefined); setSelection({}); setSidebar(false);
  }
  function back() {
    if (detail) { setDetail(undefined); setSelection({}); }
    else selectMode("overview");
  }
  function copy(project: Project) {
    void bridge.copy(quicklink(project.id)).then(() => setMessage({ text: "Raycast Quicklink copied." })).catch(showError);
  }
  async function importFile() {
    if (preview) {
      file.current?.click();
      return;
    }
    const selected = await bridge.importFile();
    if (selected) await run({ type: "import", csv: selected.csv });
  }

  commands.current = intent => {
    if (intent.type === "picker") { choose(intent.error); return; }
    if (modal) return;
    const project = projectFor(ledger, detail?.projectID ?? selection.project ?? recent?.id);
    switch (intent.type) {
      case "mode": selectMode(intent.mode); break;
      case "toggle": toggle(); break;
      case "back": back(); break;
      case "edit": {
        const session = ledger.sessions.find(item => item.id === selection.session && item.stop != null);
        if (session) setModal({ type: "session", session });
        break;
      }
      case "rename": if (project) setModal({ type: "project", project }); break;
      case "copy": if (project) copy(project); break;
      case "import": void importFile().catch(showError); break;
      case "export": void bridge.exportFile().catch(showError); break;
      case "settings": setModal({ type: "settings" }); break;
    }
  };

  function shortcuts(event: KeyboardEvent) {
    if (event.defaultPrevented || event.isComposing) return;
    const target = event.target as HTMLElement;
    if (target.matches(".row-target") && ["ArrowDown", "ArrowUp"].includes(event.key)) {
      const rows = [...document.querySelectorAll<HTMLButtonElement>(".row-target")];
      const next = rows.indexOf(target as HTMLButtonElement) + (event.key === "ArrowDown" ? 1 : -1);
      rows[Math.max(0, Math.min(rows.length - 1, next))]?.focus();
      event.preventDefault();
      return;
    }
    if (event.key === "Escape" && !modal && surface === "menu") void bridge.dismiss();
    if (!preview || !event.metaKey && !event.ctrlKey || event.altKey) return;
    const key = event.key.toLowerCase();
    const modes = { "0": "overview", "1": "day", "2": "project" } as const;
    if (key === "0" || key === "1" || key === "2") commands.current({ type: "mode", mode: modes[key] });
    else if (key === "p") choose();
    else if (key === "[") commands.current({ type: "back" });
    else if (key === "e") commands.current({ type: "edit" });
    else if (key === "t" && event.shiftKey) commands.current({ type: "toggle" });
    else if (key === "f" && event.shiftKey) void run({ type: "preferences", patch: { floating: !preferences.floating } }).catch(showError);
    else return;
    event.preventDefault();
  }

  useEffect(() => {
    document.addEventListener("keydown", shortcuts);
    return () => document.removeEventListener("keydown", shortcuts);
  });

  const close = () => setModal(undefined);
  const editor = { run, close };
  const canEdit = !loadError;
  const openJournal = () => { void bridge.show("journal").catch(showError); };

  return <>
    {surface === "journal" && <div class="layout">
      <aside class={sidebar ? "sidebar open" : "sidebar"}>
        <div class="brand"><span class="brand-icon">◴</span> Timely</div>
        <nav aria-label="Journal">
          <button aria-current={mode === "overview" ? "page" : undefined} onClick={() => selectMode("overview")}>Overview</button>
          <button aria-current={mode === "day" ? "page" : undefined} onClick={() => selectMode("day")}>By day</button>
          <button aria-current={mode === "project" ? "page" : undefined} onClick={() => selectMode("project")}>By project</button>
        </nav>
        <div class="sidebar-projects"><h2>Projects</h2>
          {ledger.projects.map(project => <button key={project.id} onClick={() => { selectMode("project"); setDetail({ projectID: project.id }); }}>
            <Dot project={project}/> {project.name}
          </button>)}
        </div>
        <button class="text" onClick={() => setModal({ type: "settings" })}>Settings</button>
      </aside>
      <div class="workspace">
        <header class="toolbar">
          <button class="sidebar-toggle" aria-expanded={sidebar} onClick={() => setSidebar(!sidebar)}>{sidebar ? "Hide sidebar" : "Show sidebar"}</button>
          {mode !== "overview" && active && <button class="text toolbar-timer" onClick={() => toggle()} aria-label="Stop Timer">
            <span class="dot live"/><span>{activeProject?.name}</span> <span class="time">{runningLabel}</span>
          </button>}
          <div class="actions">
            <button onClick={() => { setSearching(!searching); setQuery(""); }}>{searching ? "Close search" : "Search"}</button>
            <button disabled={!canEdit} onClick={() => setModal({ type: "project" })}>New Project</button>
            <button disabled={!canEdit} onClick={() => setModal({ type: "session" })}>New Session</button>
            <details class="row-menu"><summary aria-label="More actions">⋯</summary><div>
              <button disabled={!canEdit} onClick={() => commands.current({ type: "import" })}>Import CSV…</button>
              <button disabled={!canEdit} onClick={() => commands.current({ type: "export" })}>Export CSV…</button>
              <button onClick={() => void bridge.show("menu").catch(showError)}>Show Timer Menu</button>
              <button onClick={() => {
                if (preview && !preferences.floating) void bridge.show("floating").catch(showError);
                else void run({ type: "preferences", patch: { floating: !preferences.floating } }).catch(showError);
              }}>{preferences.floating ? "Hide Floating Timer" : "Show Floating Timer"}</button>
            </div></details>
          </div>
        </header>
        <main onFocusIn={event => {
          const target = (event.target as HTMLElement).closest<HTMLElement>(".row-target");
          if (target) setSelection({ project: target.dataset.project, session: target.dataset.session });
        }}>
          {searching && <input class="search" autoFocus type="search" aria-label="Search sessions and projects" placeholder="Search sessions and projects"
            value={query} onInput={event => setQuery(event.currentTarget.value)}/>}
          {loadError ? <><h1>Data Unavailable</h1><p role="alert" class="error">{loadError}</p></> :
            <Journal ledger={ledger} mode={mode} detail={detail} query={query} now={now}
              choose={() => choose()} toggle={toggle} note={session => setModal({ type: "note", session })}
              edit={session => setModal({ type: "session", session })} open={row => setDetail({ projectID: row.projectID, day: row.day })}
              back={back} rename={project => setModal({ type: "project", project })} copy={copy}/>}
        </main>
      </div>
    </div>}

    {surface === "menu" && <main class="timer-menu">
      <p class="eyebrow">Timely · Timer menu</p>
      <h1>{active ? activeProject?.name : "No timer running"}</h1>
      <div class="timer-time time">{runningLabel}</div>
      {active?.note && <p class="muted">{active.note}</p>}
      <div class="actions">
        {active && <button class="primary" onClick={() => toggle()}>Stop Timer</button>}
        <button onClick={() => choose()}>Choose Project</button>
      </div>
      <h2>Recent projects</h2>
      <ul class="project-list">{[...new Map([...recentProjects(ledger), ...ledger.projects]
        .filter(project => project.id !== active?.projectID).map(project => [project.id, project])).values()]
        .slice(0, active ? 2 : 3).map(project => <li key={project.id}>
          <button class="text" aria-label={`Start ${project.name}`} onClick={() => toggle(project.id)}><Dot project={project}/> {project.name}</button>
        </li>)}</ul>
      <footer><button onClick={() => void bridge.show("floating").catch(showError)}>Show Floating Timer</button>
        <button onClick={openJournal}>Open dashboard</button></footer>
    </main>}

    {surface === "floating" && <main class="floating">
      <div class="electrobun-webkit-app-region-drag floating-handle" aria-hidden="true"/>
      <div class="row">
        <button class="text" aria-label="Open Timely Window" onClick={openJournal}><Dot project={recent}/> {recent?.name ?? "Timely"}</button>
        <button aria-label="Hide Floating Timer" onClick={() => void bridge.dismiss().catch(showError)}>×</button>
      </div>
      <div class="row"><div class="time timer-time">{active ? runningLabel : elapsedLabel(latest ? (latest.stop ?? latest.start) - latest.start : 0)}</div>
        <button class="primary" onClick={() => toggle()}>{active ? "Stop Timer" : "Start Timer"}</button>
      </div>
      <button class="text" onClick={() => choose()}>Choose Project</button>
    </main>}

    {message && <div class={`notice ${message.error ? "error" : ""}`} role={message.error ? "alert" : "status"}>
      {message.text} <button aria-label="Dismiss message" onClick={() => setMessage(undefined)}>×</button>
    </div>}
    {preview && <input type="file" ref={file} accept=".csv,text/csv" hidden onChange={event => {
      const input = event.currentTarget;
      const selected = input.files?.[0];
      input.value = "";
      if (selected) void selected.text().then(csv => run({ type: "import", csv })).catch(showError);
    }}/>}
    <dialog ref={dialog} aria-labelledby="dialog-title" onCancel={event => { event.preventDefault(); close(); }}>
      {modal?.type === "picker" && <Picker key={modal.key} ledger={ledger} now={now} error={modal.error} {...editor}/>}
      {modal?.type === "project" && <ProjectEditor project={modal.project} {...editor}
        close={modal.returnToSession ? () => setModal({ type: "session" }) : close}
        created={modal.returnToSession ? () => setModal({ type: "session" }) : undefined}/>}
      {modal?.type === "session" && <SessionEditor ledger={ledger} session={modal.session} now={now} {...editor}
        preferredProject={detail?.projectID} newProject={() => setModal({ type: "project", returnToSession: true })}/>}
      {modal?.type === "note" && <NoteEditor session={modal.session} {...editor}/>}
      {modal?.type === "settings" && <Settings preferences={preferences} {...editor}/>}
    </dialog>
  </>;
}
