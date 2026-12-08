import Electrobun, { ApplicationMenu, BrowserView, BrowserWindow, Screen, Tray, Utils } from "electrobun/main";
import { writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { activeSession, elapsedLabel, emptyLedger, projectFor } from "../core/ledger";
import type { Intent, Snapshot, Surface } from "../core/protocol";
import { parseQuicklink, TimelyService } from "../core/service";
import { atomicWrite, LedgerStore, readOptional } from "../core/store";
import type { TimelyRPC } from "./rpc";

const support = join(homedir(), "Library", "Application Support", "Timely");
const ledgerPath = process.env.TIMELY_LEDGER_PATH ?? join(support, "ledger.json");
const preferencesPath = process.env.TIMELY_LEDGER_PATH ? `${ledgerPath}.preferences.json` : join(support, "preferences.json");
const framePath = `${preferencesPath}.floating.json`;
const viewURL = "views://timely/index.html";
const tray = new Tray({ image: "views://timely/stopwatch.png", template: true });

type WindowEntry = ReturnType<typeof createWindow>;
const windows = new Map<Surface, WindowEntry>();
const service = new TimelyService(new LedgerStore(emptyLedger(), ledgerPath), Date.now, preferencesPath, sync);
let quitting = false;

function updateTray(snapshot = service.snapshot()) {
  const active = activeSession(snapshot.ledger);
  const title = active ? `${elapsedLabel(Date.now() - active.start)} · ${projectFor(snapshot.ledger, active.projectID)?.name}` : "";
  if (title !== tray.title) tray.setTitle(title);
}

function sync(snapshot: Snapshot) {
  updateTray(snapshot);
  for (const entry of windows.values()) if (entry.ready) entry.rpc.send.snapshot(snapshot);
  const floating = windows.get("floating");
  if (snapshot.preferences.floating && !floating?.window.isVisible()) show("floating");
  if (!snapshot.preferences.floating && floating?.window.isVisible()) floating.window.hide();
}

function pickerFrame() {
  const trayBounds = tray.getBounds();
  const cursor = Screen.getCursorScreenPoint();
  const display = Screen.getAllDisplays().find(({ bounds }) =>
    cursor.x >= bounds.x && cursor.x < bounds.x + bounds.width && cursor.y >= bounds.y && cursor.y < bounds.y + bounds.height,
  ) ?? Screen.getPrimaryDisplay();
  const area = display.workArea;
  const width = 365;
  const height = 480;
  const anchor = trayBounds.width ? trayBounds.x + trayBounds.width / 2 : area.x + area.width - width / 2;
  return { x: Math.max(area.x, Math.min(anchor - width / 2, area.x + area.width - width)), y: area.y + 4, width, height };
}

function floatingFrame() {
  const width = 330;
  const height = 156;
  try {
    const position = JSON.parse(readOptional(framePath) ?? "null");
    if (position && Screen.getAllDisplays().some(({ workArea: area }) =>
      position.x >= area.x && position.x + width <= area.x + area.width &&
      position.y >= area.y && position.y + height <= area.y + area.height,
    )) return { x: position.x as number, y: position.y as number, width, height };
  } catch (error) { console.warn("Could not load the floating timer position:", error); }
  const area = Screen.getPrimaryDisplay().workArea;
  return { x: area.x + area.width - width - 24, y: area.y + 24, width, height };
}

function createWindow(surface: Surface, intent?: Intent) {
  let pending = intent;
  const rpc = BrowserView.defineRPC<TimelyRPC>({
    handlers: { requests: {
      boot: () => {
        entry.ready = true;
        const initial = pending;
        pending = undefined;
        return { snapshot: service.snapshot(), surface, intent: initial };
      },
      dispatch: action => service.dispatch(action),
      show: ({ surface, intent }) => { show(surface, intent); },
      dismiss: () => {
        if (surface === "floating") setFloating(false);
        else if (surface === "menu") closeMenu();
      },
      copy: text => Utils.clipboardWriteText(text),
      importFile: async () => {
        const [path] = await Utils.openFileDialog({ allowedFileTypes: "csv", allowsMultipleSelection: false });
        if (path) return { csv: await Bun.file(path).text() };
      },
      exportFile: async () => {
        const csv = service.export();
        const [folder] = await Utils.openFileDialog({ startingFolder: dirname(ledgerPath), canChooseFiles: false,
          canChooseDirectory: true, allowsMultipleSelection: false });
        if (!folder) return;
        const path = join(folder, "Timely-Export.csv");
        try { writeFileSync(path, csv, { flag: "wx", mode: 0o600 }); }
        catch (error) {
          if ((error as NodeJS.ErrnoException).code !== "EEXIST") throw error;
          atomicWrite(join(folder, `Timely-Export-${crypto.randomUUID().slice(0, 8)}.csv`), csv);
        }
      },
    } },
  });
  const window = new BrowserWindow({
    title: surface === "journal" ? "Timely" : surface === "menu" ? "Timer menu" : "Floating Timer",
    url: viewURL,
    navigationRules: JSON.stringify(["^*", viewURL]),
    frame: surface === "journal" ? { width: 1120, height: 780 } : surface === "menu" ? pickerFrame() : floatingFrame(),
    titleBarStyle: surface === "journal" ? "default" : "hidden",
    activate: surface !== "floating",
    rpc,
  });
  const entry = {
    window, rpc, ready: false,
    deliver(next: Intent) {
      if (entry.ready) rpc.send.intent(next);
      else pending = next;
    },
  };
  window.on("close", () => {
    if (windows.get(surface) !== entry) return;
    windows.delete(surface);
    if (surface === "floating" && !quitting) setFloating(false);
  });
  if (surface !== "journal") window.setAlwaysOnTop(true);
  if (surface === "menu") window.on("blur", () => {
    if (windows.get("menu") === entry) closeMenu();
  });
  if (surface === "floating") {
    window.setVisibleOnAllWorkspaces(true);
    let save: ReturnType<typeof setTimeout>;
    window.on("move", () => {
      clearTimeout(save);
      const position = window.getPosition();
      save = setTimeout(() => {
        try { atomicWrite(framePath, JSON.stringify(position)); }
        catch (error) { console.error("Could not save the floating timer position:", error); }
      }, 150);
    });
  }
  return entry;
}

function setFloating(floating: boolean) {
  const result = service.dispatch({ type: "preferences", patch: { floating } });
  if (!result.ok) throw new Error(result.error);
}

function show(surface: Surface, intent?: Intent) {
  if (surface === "floating" && !service.snapshot().preferences.floating) {
    setFloating(true);
    return;
  }
  if (surface !== "menu") closeMenu();
  let entry = windows.get(surface);
  if (!entry) {
    entry = createWindow(surface, intent);
    windows.set(surface, entry);
    return;
  }
  if (surface === "floating") entry.window.showInactive();
  else {
    entry.window.unminimize();
    entry.window.show();
    entry.window.activate();
  }
  if (intent) entry.deliver(intent);
}

function toggleMenu() {
  if (windows.has("menu")) closeMenu();
  else show("menu");
}

function closeMenu() {
  const entry = windows.get("menu");
  windows.delete("menu");
  entry?.window.close();
}

tray.on("tray-clicked", toggleMenu);
ApplicationMenu.setApplicationMenu([
  { label: "Timely", submenu: [
    { label: "Open Project Picker", action: "picker", accelerator: "CmdOrCtrl+P" },
    { label: "Open Journal", action: "journal", accelerator: "CmdOrCtrl+J" },
    { label: "Open Dashboard", action: "journal", accelerator: "CmdOrCtrl+D" },
    { label: "Settings…", action: "settings", accelerator: "CmdOrCtrl+," },
    { type: "separator" }, { role: "quit" },
  ] },
  { label: "File", submenu: [{ label: "Import CSV…", action: "import" }, { label: "Export CSV…", action: "export" }] },
  { label: "Timer", submenu: [
    { label: "Show Timer Menu", action: "menu" },
    { label: "Start / Stop Timer", action: "toggle", accelerator: "CmdOrCtrl+Shift+T" },
    { label: "Choose Project…", action: "picker" },
  ] },
  { label: "Edit", submenu: [
    { role: "cut" }, { role: "copy" }, { role: "paste" }, { role: "selectAll" }, { type: "separator" },
    { label: "Edit Session…", action: "edit", accelerator: "CmdOrCtrl+E" },
    { label: "Rename Project…", action: "rename" }, { label: "Copy Raycast Quicklink", action: "copy" },
  ] },
  { label: "View", submenu: [
    { label: "Show / Hide Floating Timer", action: "floating", accelerator: "CmdOrCtrl+Shift+F" },
    { label: "Overview", action: "overview", accelerator: "CmdOrCtrl+0" },
    { label: "By Day", action: "day", accelerator: "CmdOrCtrl+1" },
    { label: "By Project", action: "project", accelerator: "CmdOrCtrl+2" },
    { label: "Back", action: "back", accelerator: "CmdOrCtrl+[" },
  ] },
  { label: "Window", submenu: [{ role: "close" }, { role: "minimize" }] },
]);

Electrobun.events.on("application-menu-clicked", (event: { data: { action: string } }) => {
  const action = event.data.action;
  switch (action) {
    case "menu": toggleMenu(); break;
    case "picker": show("menu", { type: "picker" }); break;
    case "floating": setFloating(!service.snapshot().preferences.floating); break;
    case "journal": show("journal"); break;
    case "overview": case "day": case "project": show("journal", { type: "mode", mode: action }); break;
    case "settings": case "toggle": case "back": case "edit": case "rename": case "copy": case "import": case "export":
      show("journal", { type: action });
  }
});

let launch: ReturnType<typeof setTimeout>;
Electrobun.events.on("open-url", (event: { data: { url: string } }) => {
  if (!parseQuicklink(event.data.url)) return;
  clearTimeout(launch);
  const route = service.follow(event.data.url);
  if (route?.open === "journal") show("journal");
  else if (route?.open === "picker") show("menu", { type: "picker", error: route.error });
  else closeMenu();
});
Electrobun.events.on("reopen", () => show("journal"));
Electrobun.events.on("before-quit", () => { quitting = true; });
// macOS can deliver an initial URL immediately after the main process starts.
launch = setTimeout(() => show("journal"), 250);
sync(service.snapshot());
setInterval(updateTray, 1000);
