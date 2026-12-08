import { newestFirst, projectFor } from "./ledger";
import type { Ledger, Session } from "./ledger";

export interface Interval { start: number; end: number }

export function dayStart(time: number) {
  const date = new Date(time);
  return date.setHours(0, 0, 0, 0);
}

export function shiftDays(time: number, offset: number) {
  const date = new Date(time);
  date.setDate(date.getDate() + offset);
  return dayStart(+date);
}

export function dayInterval(time: number): Interval {
  return { start: dayStart(time), end: shiftDays(time, 1) };
}

export function weekInterval(now: number, offset = 0): Interval {
  const weekday = (new Date(now).getDay() + 6) % 7;
  const start = shiftDays(now, offset * 7 - weekday);
  return { start, end: shiftDays(start, 7) };
}

export function overlaps(session: Session, interval: Interval, end: number) {
  return session.start === end
    ? interval.start <= end && end < interval.end
    : session.start < interval.end && end > interval.start;
}

export function durationIn(sessions: Session[], interval?: Interval, now?: number) {
  return sessions.reduce((sum, session) => {
    const stop = session.stop ?? now;
    if (stop == null) return sum;
    const start = Math.max(session.start, interval?.start ?? -Infinity);
    return sum + Math.max(0, Math.min(stop, interval?.end ?? Infinity) - start);
  }, 0);
}

export interface Summary { projectID: string; day?: number; duration: number; name: string }
const projectOrder = new Intl.Collator(undefined, { numeric: true });

export function occupiedDays(session: Session, end: number) {
  const days = [];
  for (let day = dayStart(session.start); day < end || !days.length; day = shiftDays(day, 1)) {
    days.push(day);
  }
  return days;
}

export function summaries(ledger: Ledger, byDay: boolean): Summary[] {
  if (!byDay) {
    return ledger.projects.map(project => ({
      projectID: project.id, name: project.name,
      duration: durationIn(ledger.sessions.filter(session => session.projectID === project.id)),
    })).sort((a, b) => b.duration - a.duration || projectOrder.compare(a.name, b.name));
  }
  const totals = new Map<string, Summary>();
  for (const session of ledger.sessions) {
    if (session.stop == null) continue;
    for (const day of occupiedDays(session, session.stop)) {
      const key = `${day}/${session.projectID}`;
      const duration = durationIn([session], dayInterval(day));
      const existing = totals.get(key);
      if (existing) existing.duration += duration;
      else totals.set(key, { projectID: session.projectID, day, duration, name: projectFor(ledger, session.projectID)!.name });
    }
  }
  return [...totals.values()].sort((a, b) => b.day! - a.day! || projectOrder.compare(a.name, b.name));
}

export function completedSessions(ledger: Ledger, summary: Pick<Summary, "projectID" | "day">) {
  const day = summary.day == null ? undefined : dayInterval(summary.day);
  return ledger.sessions.filter(session => session.projectID === summary.projectID && session.stop != null &&
    (!day || overlaps(session, day, session.stop))).sort(newestFirst);
}
