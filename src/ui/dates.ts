import { parse } from "chrono-node";
import { shiftDays } from "../core/calendar";

export function inputDate(time: number) {
  const date = new Date(time);
  const pad = (value: number) => String(value).padStart(2, "0");
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(date.getHours())}:${pad(date.getMinutes())}:${pad(date.getSeconds())}`;
}

export function parseInputDate(text: string) {
  if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2})?$/.test(text)) return NaN;
  const time = +new Date(text);
  return Number.isFinite(time) && inputDate(time) === (text.length === 16 ? `${text}:00` : text) ? time : NaN;
}

export function naturalDate(text: string, original: number, now: number) {
  const phrase = text.trim().toLowerCase();
  if (!phrase) return original;
  if (phrase === "today" || phrase === "yesterday") {
    return parseInputDate(inputDate(shiftDays(now, phrase === "today" ? 0 : -1)).slice(0, 10) + inputDate(original).slice(10));
  }
  // A bare time is on the field’s selected date, while explicit dates are
  // relative to the live (or fixture) clock. Reject fragments and ranges.
  const normalized = phrase.replace(/(\d{1,2})\.(\d{2})(?=\s*(?:[ap]\.?m|$))/g, "$1:$2");
  const onlyTime = /^\d{1,2}(?::\d{2}(?::\d{2})?)?\s*(?:[ap]\.?m\.?)?$/.test(normalized);
  if (onlyTime && !Number.isFinite(original)) return NaN;
  const [result, extra] = parse(normalized, new Date(onlyTime ? original : now));
  if (!result || extra || result.index !== 0 || result.text.length !== normalized.length || result.end ||
      !result.start.isCertain("hour")) return NaN;
  const date = result.start.date();
  return date.getHours() === result.start.get("hour") && date.getMinutes() === result.start.get("minute") ? +date : NaN;
}

const dayFormat = new Intl.DateTimeFormat(undefined, { weekday: "short", month: "short", day: "numeric", year: "numeric" });
const timestampFormat = new Intl.DateTimeFormat(undefined, { dateStyle: "short", timeStyle: "medium" });
export const dayLabel = (time: number) => dayFormat.format(time);
export const timestampLabel = (time: number) => timestampFormat.format(time);
