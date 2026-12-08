import { parse } from "csv-parse/sync";
import { activeSession, createProject, elapsedLabel, exactMatch, newestFirst, projectFor } from "./ledger";
import type { Ledger } from "./ledger";

export const csvHeader = [
  "Type", "Description", "Metadata", "Project", "Import Source", "Start Date", "Start Time",
  "End Date", "End Time", "Duration", "Hourly Rate (h)", "Billable Amount", "Currency", "Paid",
];

function localTimestamp(date: string, time: string) {
  const parts = /^(\d{2})\/(\d{2})\/(\d{4}) (\d{2}):(\d{2}):(\d{2})$/.exec(`${date} ${time}`);
  if (!parts) return NaN;
  const [, day, month, year, hour, minute, second] = parts.map(Number);
  const result = new Date(0);
  result.setFullYear(year, month - 1, day);
  result.setHours(hour, minute, second, 0);
  const [actualDate, actualTime] = csvDate(+result);
  return actualDate === date && actualTime === time ? +result : NaN;
}

function csvDate(timestamp: number) {
  const date = new Date(timestamp);
  const pad = (part: number) => String(part).padStart(2, "0");
  return [
    `${pad(date.getDate())}/${pad(date.getMonth() + 1)}/${String(date.getFullYear()).padStart(4, "0")}`,
    [date.getHours(), date.getMinutes(), date.getSeconds()].map(pad).join(":"),
  ];
}

// Called inside a store transaction: any bad row rolls back the whole import.
export function importCSV(ledger: Ledger, text: string) {
  let rows: string[][];
  const invalid = "This isn’t a supported TimeScribe CSV file.";
  try { rows = parse(text, { bom: true, relax_column_count: true }); }
  catch { throw new Error(invalid); }
  if (rows[0]?.length !== csvHeader.length || !csvHeader.every((field, i) => field === rows[0][i])) {
    throw new Error(invalid);
  }
  let added = 0;
  for (const [index, row] of rows.slice(1).entries()) {
    if (row.every(field => !field)) continue;
    const error = new Error(`Check the project or timestamps in CSV row ${index + 2}.`);
    if (row.length !== csvHeader.length) throw error;
    const [type, note, , projectName, , startDate, startTime, endDate, endTime] = row;
    if (type === "break") continue;
    const start = localTimestamp(startDate, startTime);
    const stop = endDate || endTime ? localTimestamp(endDate, endTime) : undefined;
    if (type !== "work" || !Number.isFinite(start) || (stop != null && (!Number.isFinite(stop) || stop < start))) {
      throw error;
    }
    const name = projectName.trim() || "Unassigned";
    const project = exactMatch(ledger, name) ?? createProject(ledger, name);
    if (ledger.sessions.some(session => session.projectID === project.id && session.start === start && session.stop === stop)) continue;
    if (stop == null && activeSession(ledger)) throw new Error("Stop the current timer before importing a running session.");
    ledger.sessions.push({ id: crypto.randomUUID(), projectID: project.id, start, stop, note: note.trim() ? note : undefined });
    added++;
  }
  return added;
}

export function exportCSV(ledger: Ledger) {
  const rows = ledger.sessions.toSorted(newestFirst).map(session => [
    "work", session.note ?? "", "", projectFor(ledger, session.projectID)!.name, "",
    ...csvDate(session.start), ...(session.stop == null ? ["", ""] : csvDate(session.stop)),
    session.stop == null ? "" : elapsedLabel(session.stop - session.start), "", "", "", "",
  ]);
  return [csvHeader, ...rows].map(row => row.map(field => `"${field.replaceAll('"', '""')}"`).join(",")).join("\r\n") + "\r\n";
}
