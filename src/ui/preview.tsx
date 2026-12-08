import type { Boot, Result } from "../core/protocol";
import { mount } from "./app";

const params = new URLSearchParams(location.search);
const fixture = params.get("fixture") ?? "active";
const id = sessionStorage.getItem("timely-preview") ?? crypto.randomUUID();
sessionStorage.setItem("timely-preview", id);
const base = `/api/${encodeURIComponent(fixture)}/${id}`;

async function request<T>(operation: string, options?: RequestInit): Promise<T> {
  const response = await fetch(`${base}/${operation}`, options);
  if (!response.ok) throw new Error(await response.text());
  return response.json();
}

void mount({
  boot: async () => {
    const initial = await request<Boot>(`boot?${params}`);
    if (params.has("quicklink") || params.has("picker")) {
      params.delete("quicklink");
      params.delete("picker");
      params.set("surface", initial.surface);
      history.replaceState(null, "", `/?${params}`);
    }
    return initial;
  },
  dispatch: action => request<Result>("dispatch", {
    method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(action),
  }),
  show: async (surface, intent) => {
    params.set("surface", surface);
    if (intent?.type === "picker") params.set("picker", "1");
    location.assign(`/?${params}`);
  },
  dismiss: async () => {
    if (params.get("surface") === "floating") await request<Result>("dispatch", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ type: "preferences", patch: { floating: false } }),
    });
    params.delete("surface");
    location.assign(`/?${params}`);
  },
  copy: text => navigator.clipboard.writeText(text),
  importFile: async () => undefined,
  exportFile: async () => {
    const link = document.createElement("a");
    link.href = `${base}/export`;
    link.download = "Timely-Export.csv";
    link.click();
  },
  listen: () => () => {},
}, true);
