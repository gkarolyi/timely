/** @jsxImportSource preact */
import { useMemo, useState } from "preact/hooks";
import { completedSessions, dayInterval, durationIn, overlaps, shiftDays, summaries, weekInterval } from "../core/calendar";
import type { Summary } from "../core/calendar";
import { activeSession, elapsedLabel, nameKey, newestFirst, projectFor } from "../core/ledger";
import type { Ledger, Project, Session } from "../core/ledger";
import type { Mode } from "../core/protocol";
import { dayLabel, timestampLabel } from "./dates";

export function Dot({ project }: { project?: Project }) {
  const color = project?.colorHex?.replace(/^#/, "");
  return <span class="dot" aria-hidden="true" style={color && /^[a-f\d]{6}$/i.test(color) ? { background: `#${color}` } : {}}/>;
}

interface Props {
  ledger: Ledger;
  mode: Mode;
  detail?: Pick<Summary, "projectID" | "day">;
  query: string;
  now: number;
  choose(): void;
  toggle(id?: string): void;
  note(session: Session): void;
  edit(session: Session): void;
  open(summary: Pick<Summary, "projectID" | "day">): void;
  back(): void;
  rename(project: Project): void;
  copy(project: Project): void;
}

function SessionList({ sessions, ledger, edit }: Pick<Props, "ledger" | "edit"> & { sessions: Session[] }) {
  if (!sessions.length) return <p class="empty">No completed sessions.</p>;
  return <table>
    <thead><tr><th>Session</th><th>Start</th><th>End</th><th>Duration</th></tr></thead>
    <tbody>{sessions.map(session => {
      const project = projectFor(ledger, session.projectID);
      return <tr key={session.id} onDblClick={() => edit(session)}>
        <td><button class="text row-target" data-session={session.id} onClick={() => edit(session)}>
          <Dot project={project}/><span>{session.note || project?.name}{session.note && <small>{project?.name}</small>}</span>
        </button></td>
        <td>{timestampLabel(session.start)}</td><td>{timestampLabel(session.stop!)}</td>
        <td class="time">{elapsedLabel(session.stop! - session.start)}</td>
      </tr>;
    })}</tbody>
  </table>;
}

export function Journal(props: Props) {
  const { ledger, mode, detail, query, now, choose, toggle, note, edit, open, back, rename, copy } = props;
  const [weekOffset, setWeekOffset] = useState(0);
  const [selectedDay, selectDay] = useState<number>();
  const [period, setPeriod] = useState("Today");
  const [projectPeriod, setProjectPeriod] = useState("All time");
  const active = activeSession(ledger);
  const week = weekInterval(now, weekOffset);
  const today = dayInterval(now);
  const day = selectedDay ?? (weekOffset === 0 ? today.start : week.start);
  const needle = nameKey(query);
  const matches = (session: Session) => nameKey(session.note ?? "").includes(needle) ||
    nameKey(projectFor(ledger, session.projectID)?.name ?? "").includes(needle);

  const sessions = ledger.sessions.filter(session => session.stop != null);
  const totals = useMemo(() => mode === "overview" ? [] : summaries(ledger, mode === "day"), [ledger, mode]);
  const weekControls = <div class="actions">
    <button aria-label="Previous week" onClick={() => { setWeekOffset(weekOffset - 1); selectDay(undefined); }}>←</button>
    <button onClick={() => { setWeekOffset(0); selectDay(undefined); }}>{weekOffset ? "Back to this week" : "This week"}</button>
    <button aria-label="Next week" onClick={() => { setWeekOffset(weekOffset + 1); selectDay(undefined); }}>→</button>
  </div>;

  if (detail) {
    const project = projectFor(ledger, detail.projectID)!;
    const interval = detail.day != null ? dayInterval(detail.day) : projectPeriod === "This week" ? week : undefined;
    const history = completedSessions(ledger, detail).filter(session => !interval || overlaps(session, interval, session.stop!));
    return <>
      <button onClick={back}>← Back</button>
      <div class="section-heading"><div><p class="eyebrow">Project history</p><h1><Dot project={project}/> {project.name}</h1>
        {detail.day != null && <p class="muted">{dayLabel(detail.day)}</p>}</div>
        <strong class="time total">{elapsedLabel(durationIn(history, interval))}</strong>
      </div>
      <div class="actions">
        <button onClick={() => toggle(project.id)}>{active?.projectID === project.id ? "Stop" : "Start"} {project.name}</button>
        <button onClick={() => rename(project)}>Rename Project…</button>
        <button onClick={() => copy(project)}>Copy Raycast Quicklink</button>
        {detail.day == null && <label class="inline">Period<select value={projectPeriod} onChange={event => setProjectPeriod(event.currentTarget.value)}>
          <option>All time</option><option>This week</option>
        </select></label>}
        {detail.day == null && projectPeriod === "This week" && weekControls}
      </div>
      <SessionList ledger={ledger} sessions={history.filter(matches)} edit={edit}/>
    </>;
  }

  if (needle) {
    const matchesInPeriod = mode !== "day" ? sessions : sessions.filter(session => overlaps(session, week, session.stop!));
    const matching = matchesInPeriod.filter(matches).sort(newestFirst);
    return <><h1>Search results</h1>
      <div class="actions">{ledger.projects.filter(project => nameKey(project.name).includes(needle)).map(project =>
        <button class="row-target" data-project={project.id} key={project.id} onClick={() => open({ projectID: project.id })}><Dot project={project}/> {project.name}</button>)}</div>
      <SessionList ledger={ledger} sessions={matching} edit={edit}/>
    </>;
  }

  if (mode === "day") {
    const rows = totals.filter(summary => summary.day === day);
    const history = sessions.filter(session => overlaps(session, dayInterval(day), session.stop!)).sort(newestFirst);
    return <>
      <div class="section-heading"><div><p class="eyebrow">Journal · By day</p><h1>{dayLabel(day)}</h1></div>{weekControls}</div>
      <div class="week" aria-label="Week days">
        {Array.from({ length: 7 }, (_, index) => shiftDays(week.start, index)).map(date => <button key={date}
          aria-pressed={date === day} aria-label={dayLabel(date)} onClick={() => selectDay(date)}>
          <span>{new Date(date).toLocaleDateString(undefined, { weekday: "short" })}</span><strong>{new Date(date).getDate()}</strong>
          <small class="time">{elapsedLabel(durationIn(sessions, dayInterval(date)))}</small>
        </button>)}
      </div>
      <div class="section-heading"><h2>Daily totals</h2><strong class="time">{elapsedLabel(durationIn(history, dayInterval(day)))}</strong></div>
      <SummaryList rows={rows} ledger={ledger} open={open} rename={rename} copy={copy}/>
      <h2>Sessions</h2><SessionList ledger={ledger} sessions={history} edit={edit}/>
      <p class="muted">Week total <strong class="time">{elapsedLabel(durationIn(sessions, week))}</strong></p>
    </>;
  }

  if (mode === "project") {
    return <><p class="eyebrow">Journal · All time</p><h1>By project</h1>
      <SummaryList rows={totals} ledger={ledger} open={open} rename={rename} copy={copy}/>
    </>;
  }

  const interval = period === "Today" ? today : period === "This week" ? weekInterval(now) : undefined;
  const projects = ledger.projects.map(project => ({
    ...project, duration: durationIn(sessions.filter(session => session.projectID === project.id), interval),
  }));
  return <>
    <div class="section-heading"><div><p class="eyebrow">{dayLabel(now)}</p><h1>Today</h1></div>
      <div class="total time">{elapsedLabel(durationIn(sessions, today))}<small>completed today</small></div>
    </div>
    <section class="timer-card" aria-label="Timer">
      <div class="timer-meta"><span class={`dot ${active ? "live" : ""}`}/>{active ? "Tracking now" : "Timer idle"}</div>
      <div class="timer-time time">{elapsedLabel(active ? now - active.start : 0)}</div>
      <div class="actions timer-actions">
        <button class="primary" onClick={() => toggle()}>{active ? "Stop Timer" : "Start Timer"}</button>
        <button aria-label="Choose project" onClick={choose}>{projectFor(ledger, active?.projectID)?.name ?? "Choose Project"}</button>
        {active && <button class="text" aria-label="Edit description" onClick={() => note(active)}>{active.note || "Add a description"}</button>}
      </div>
    </section>
    <div class="section-heading"><h2>Projects</h2><label class="inline">Period<select value={period} onChange={event => setPeriod(event.currentTarget.value)}>
      <option>Today</option><option>This week</option><option>All time</option>
    </select></label></div>
    {!projects.length && <p class="empty">No projects yet. Create a project to start tracking.</p>}
    <ul class="project-list">{projects.map(project => <li key={project.id}>
      <button class="text row-target" data-project={project.id} onClick={() => open({ projectID: project.id })}><Dot project={project}/> {project.name}</button>
      <strong class="time">{elapsedLabel(project.duration)}</strong>
      <button aria-label={`${active?.projectID === project.id ? "Stop" : "Start"} ${project.name}`} onClick={() => toggle(project.id)}>
        {active?.projectID === project.id ? "Stop" : "Start"}
      </button>
    </li>)}</ul>
    <p class="muted">This week <strong class="time">{elapsedLabel(durationIn(sessions, weekInterval(now)))}</strong></p>
  </>;
}

function SummaryList({ rows, ledger, open, rename, copy }: Pick<Props, "ledger" | "open" | "rename" | "copy"> & { rows: Summary[] }) {
  if (!rows.length) return <p class="empty">Nothing to summarize yet.</p>;
  return <ul class="project-list">{rows.map(row => {
    const project = projectFor(ledger, row.projectID)!;
    return <li key={project.id} onContextMenu={event => {
      event.preventDefault();
      event.currentTarget.querySelector("details")!.open = true;
      event.currentTarget.querySelector("summary")?.focus();
    }}>
      <button class="text row-target" data-project={project.id} onClick={() => open(row)}><Dot project={project}/> {row.name}</button>
      <strong class="time">{elapsedLabel(row.duration)}</strong>
      <details class="row-menu"><summary aria-label={`Actions for ${row.name}`}>⋯</summary>
        <div><button onClick={() => rename(project)}>Rename Project…</button>
          <button onClick={() => copy(project)}>Copy Raycast Quicklink</button></div>
      </details>
    </li>;
  })}</ul>;
}
