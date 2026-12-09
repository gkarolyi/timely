import { chromium } from "@playwright/test";
import { mkdir } from "node:fs/promises";
import { resolve } from "node:path";
import { browserPreferences } from "../../scripts/scenes";
import index from "./index.html";

const serve = Bun.argv.includes("--serve");
const server = Bun.serve({
  hostname: "127.0.0.1", port: serve ? 4319 : 0,
  routes: { "/": index }, development: serve && { hmr: true },
});

if (serve) {
  for (const direction of ["journal", "focus", "week"]) console.log(new URL(`/?direction=${direction}`, server.url).href);
} else {
  const target = resolve("artifacts/design-directions");
  try {
    await mkdir(target, { recursive: true });
    const browser = await chromium.launch({ headless: true });
    try {
      for (const [direction, viewport] of [
        ["journal", { width: 900, height: 505 }],
        ["focus", { width: 445, height: 525 }],
        ["week", { width: 900, height: 515 }],
      ] as const) {
        const page = await browser.newPage({ ...browserPreferences, viewport });
        try {
          await page.goto(new URL(`/?direction=${direction}`, server.url).href);
          await page.getByRole("region", { name: "Current timer" }).waitFor();
          await page.evaluate(() => document.fonts.ready.then(() => undefined));
          for (const view of ["day", "project"]) {
            await page.getByRole("button", { name: `By ${view}`, exact: true }).click();
            const path = resolve(target, `${direction}-${view}.png`);
            await page.screenshot({ path, animations: "disabled", fullPage: true });
            console.log(path);
          }
        } finally { await page.close(); }
      }
    } finally { await browser.close(); }
  } finally { await server.stop(true); }
}
