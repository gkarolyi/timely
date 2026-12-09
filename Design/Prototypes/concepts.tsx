/** @jsxImportSource preact */
import { render } from "preact";
import { useState } from "preact/hooks";
import { dayInterval, dayStart, durationIn, overlaps, shiftDays, summaries, weekInterval } from "../../src/core/calendar";
import { activeSession, elapsedLabel, newestFirst, projectFor } from "../../src/core/ledger";
import type { Project, Session } from "../../src/core/ledger";
import { fixtureLedger, fixtureNow, studioID } from "../../scripts/fixtures";

type Direction = "journal" | "focus" | "week";
type View = "day" | "project";
const ledger = fixtureLedger("active");
const active = activeSession(ledger)!;
const completed = ledger.sessions.filter(session => session.stop != null).sort(newestFirst);
const currentDay = dayStart(fixtureNow);
const colors = ["#4b9275", "#7862bf", "#ad7337"];

function date(timestamp: number, options: Intl.DateTimeFormatOptions) {
  return new Intl.DateTimeFormat("en-US", options).format(timestamp);
}

function time(timestamp: number) {
  return date(timestamp, { hour: "numeric", minute: "2-digit", hour12: false });
}

function duration(milliseconds: number) {
  const minutes = Math.floor(milliseconds / 60000);
  if (minutes < 60) return `${minutes}m`;
  return `${Math.floor(minutes / 60)}h ${String(minutes % 60).padStart(2, "0")}m`;
}

function Dot({ project }: { project: Project }) {
  const index = ledger.projects.indexOf(project);
  return <span class="dot" style={{ background: colors[index] }}/>;
}

function ClockIcon() {
  return <svg aria-hidden="true" width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.65">
    <circle cx="12" cy="13" r="7.4"/><path d="M12 8.8V13l2.5 1.8M9.5 2.7h5M12 2.7v2.8m5.7 1.7 1.5-1.5"/>
  </svg>;
}

function SessionRows({ sessions, compact = false, dates = false }: { sessions: Session[]; compact?: boolean; dates?: boolean }) {
  if (!sessions.length) return <p class="empty">No recorded time on this day.</p>;
  return <ul class={`sessions ${compact ? "compact" : ""}`}>
    {sessions.map(session => {
      const project = projectFor(ledger, session.projectID)!;
      const projectFirst = compact && !dates;
      return <li key={session.id}>
        <Dot project={project}/>
        <div class="session-name"><strong>{projectFirst ? project.name : session.note || project.name}</strong>
          {!dates && <small>{projectFirst ? session.note : project.name}</small>}</div>
        <span class="session-time">{dates ? date(session.start, { month: "short", day: "numeric" }) + " · " : ""}
          {time(session.start)}–{time(session.stop!)}</span>
        <span class="duration">{duration(session.stop! - session.start)}</span>
      </li>;
    })}
  </ul>;
}

function Prototype({ direction, initialView }: { direction: Direction; initialView: View }) {
  const [view, setView] = useState<View>(initialView);
  const [day, setDay] = useState(currentDay);
  const [projectID, setProjectID] = useState(studioID);
  const [weekOffset, setWeekOffset] = useState(0);
  const [running, setRunning] = useState(true);
  const [currentProject, setCurrentProject] = useState(active.projectID);
  const timerProject = projectFor(ledger, currentProject)!;
  const daySessions = completed.filter(session => overlaps(session, dayInterval(day), session.stop!));
  const projectSessions = completed.filter(session => session.projectID === projectID);
  const project = projectFor(ledger, projectID)!;
  const week = weekInterval(currentDay, weekOffset);

  function shiftWeek(offset: number) {
    const next = weekOffset + offset;
    setWeekOffset(next);
    setDay(next === 0 ? currentDay : weekInterval(currentDay, next).start);
  }

  const tabs = <nav class="tabs" aria-label="Time history">
    <button aria-pressed={view === "day"} onClick={() => setView("day")}>By day</button>
    <button aria-pressed={view === "project"} onClick={() => setView("project")}>By project</button>
  </nav>;
  const brand = <div class="brand"><ClockIcon/><span>Timely</span></div>;
  const elapsed = running && currentProject === active.projectID ? elapsedLabel(fixtureNow - active.start) : "00:00:00";
  const timer = <section class="timer" aria-label="Current timer">
    <div class="timer-info">
      <div class="signal"><span class={`status-dot ${running ? "running" : ""}`}/>{running ? "Tracking now" : "Timer paused"}</div>
      <label class="project-select"><span class="sr-only">Current project</span>
        <select value={currentProject} onChange={event => setCurrentProject(event.currentTarget.value)}>
          {ledger.projects.map(item => <option key={item.id} value={item.id}>{item.name}</option>)}
        </select>
      </label>
      {direction === "focus" && <p>{currentProject === active.projectID ? active.note : timerProject.name}</p>}
    </div>
    <div class="timer-controls"><span class="elapsed">{elapsed}</span>
      <button class="timer-button" onClick={() => setRunning(!running)}><span aria-hidden="true">{running ? "■" : "▶"}</span>
        {running ? "Stop" : "Start"}</button>
    </div>
  </section>;
  const heading = day === currentDay ? "Today" : date(day, { weekday: "long" });
  const dayLabel = date(day, { weekday: "long", month: "long", day: "numeric" });
  const dayTotal = duration(durationIn(daySessions, dayInterval(day)));
  const projectTotal = duration(durationIn(projectSessions));
  const projectList = <div class="project-list" aria-label="Project totals">
    {summaries(ledger, false).map(row => {
      const item = projectFor(ledger, row.projectID)!;
      return <button key={row.projectID} aria-pressed={view === "project" && projectID === row.projectID} onClick={() => {
        setProjectID(row.projectID); setView("project");
      }}><Dot project={item}/><span>{row.name}</span><strong>{duration(row.duration)}</strong></button>;
    })}
  </div>;
  const dayControls = <div class="date-controls" aria-label="Browse days">
    <button aria-label="Previous day" onClick={() => setDay(shiftDays(day, -1))}>‹</button>
    <button aria-label="Next day" onClick={() => setDay(shiftDays(day, 1))}>›</button>
  </div>;

  if (direction === "focus") {
    return <div class="window focus">
      <header>{brand}<span class="header-hint">Timer</span></header>
      {timer}
      <main>
        <div class="history-head"><h1>History</h1>{tabs}</div>
        {view === "day" ? <>
          <div class="compact-heading"><h2>{heading}</h2><span>{dayTotal} recorded</span>{dayControls}</div>
          <SessionRows sessions={daySessions} compact/>
        </> : <>
          {projectList}
          <div class="compact-heading"><h2>{project.name}</h2><span>{projectTotal} all time</span></div>
          <SessionRows sessions={projectSessions} compact dates/>
        </>}
      </main>
    </div>;
  }

  if (direction === "week") {
    return <div class="window week">
      <header>{brand}{tabs}</header>
      {timer}
      <main>
        <div class="week-head">
          <div><p class="meta">Week of {date(week.start, { month: "long", day: "numeric" })}</p>
            <h1>{weekOffset === 0 ? "This week" : date(week.start, { month: "short", day: "numeric" })}</h1></div>
          <div class="week-summary"><strong>{duration(durationIn(completed, week))}</strong><small>recorded this week</small></div>
          <div class="date-controls">
            <button aria-label="Previous week" onClick={() => shiftWeek(-1)}>‹</button>
            <button aria-label="Next week" onClick={() => shiftWeek(1)}>›</button>
          </div>
        </div>
        <div class="week-days">
          {Array.from({ length: 7 }, (_, index) => shiftDays(week.start, index)).map(item => {
            const interval = dayInterval(item);
            const total = durationIn(completed, interval);
            return <button key={item} aria-pressed={view === "day" && item === day} aria-label={date(item, { dateStyle: "full" })}
              onClick={() => { setDay(item); setView("day"); }}>
              <span class="weekday">{date(item, { weekday: "short" })}</span><strong>{new Date(item).getDate()}</strong>
              <span class="week-totals">{total ? duration(total) : "–"}</span>
              <span class="activity-track">{total > 0 && <span style={{ width: `${Math.min(100, total / 144000)}%` }}/>}</span>
            </button>;
          })}
        </div>
        <div class="week-history">
          <section><div class="compact-heading"><h2>{view === "day" ? heading : project.name}</h2>
            <span>{view === "day" ? dayTotal : projectTotal}</span></div>
            <SessionRows sessions={view === "day" ? daySessions : projectSessions} dates={view === "project"}/>
          </section>
          <aside><h2>Projects</h2><p class="meta">All recorded time</p>{projectList}</aside>
        </div>
      </main>
    </div>;
  }

  return <div class="window journal">
    <header>{brand}{tabs}</header>
    <main>
      {timer}
      <div class="title-block">
        <div><p class="meta">{view === "day" ? dayLabel : "All recorded time"}</p>
          <h1>{view === "day" ? heading : "Projects"}</h1></div>
        {view === "day" && <><div class="journal-total"><strong>{dayTotal}</strong><small>recorded time</small></div>{dayControls}</>}
      </div>
      {view === "day" ? <>
        <div class="table-label"><span>Session</span><span>Time</span><span>Duration</span></div>
        <SessionRows sessions={daySessions}/>
      </> : <div class="journal-projects">
        {projectList}
        <section><div class="compact-heading"><h2>{project.name}</h2><span>{projectTotal} all time</span></div>
          <SessionRows sessions={projectSessions} dates/></section>
      </div>}
    </main>
  </div>;
}

const params = new URLSearchParams(location.search);
const direction = params.get("direction");
render(<Prototype direction={direction === "focus" || direction === "week" ? direction : "journal"}
  initialView={params.get("view") === "project" ? "project" : "day"}/>, document.getElementById("prototype")!);
