import { chromium } from "@playwright/test";
import { mkdir } from "node:fs/promises";
import { resolve } from "node:path";
import { parseArgs } from "node:util";
import { browserPreferences, openScene, scenes } from "./scenes";

const { values, positionals } = parseArgs({
  args: Bun.argv.slice(2),
  allowPositionals: true,
  options: { out: { type: "string", default: "artifacts/screenshots" }, list: { type: "boolean" } },
});
const names = Object.keys(scenes) as (keyof typeof scenes)[];
if (values.list) {
  console.log(names.join("\n"));
  process.exit(0);
}
const requested = positionals.length ? positionals : names;
for (const name of requested) {
  if (!names.some(scene => scene === name)) throw new Error(`Unknown scene "${name}". Run bun run capture --list.`);
}

const destination = resolve(values.out!);
await mkdir(destination, { recursive: true });
process.env.TIMELY_PREVIEW_PORT = "0";
process.env.TIMELY_PREVIEW_TEST = "1";
const { server } = await import("./preview");
try {
  const browser = await chromium.launch({ headless: true });
  try {
    for (const name of requested as typeof names) {
      // A new context starts with independent preferences and a clean fixture.
      const context = await browser.newContext({ ...browserPreferences, baseURL: server.url.href });
      try {
        const page = await context.newPage();
        await openScene(page, scenes[name]);
        const path = resolve(destination, `${name}.png`);
        await page.screenshot({ path, animations: "disabled" });
        console.log(path);
      } finally { await context.close(); }
    }
  } finally { await browser.close(); }
} finally { await server.stop(true); }
