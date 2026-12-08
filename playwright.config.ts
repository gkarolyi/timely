import { defineConfig } from "@playwright/test";
import { browserPreferences } from "./scripts/scenes";

const port = Number(process.env.TIMELY_TEST_PORT ?? 4318);
const baseURL = `http://127.0.0.1:${port}`;

export default defineConfig({
  testDir: "./tests/ui",
  fullyParallel: true,
  forbidOnly: !!process.env.CI,
  workers: process.env.CI ? 2 : 4,
  reporter: [["list"], ["html", { open: "never" }]],
  snapshotPathTemplate: "{testDir}/snapshots/{testFilePath}/{arg}-{platform}{ext}",
  expect: { toHaveScreenshot: { animations: "disabled", maxDiffPixelRatio: 0.001 } },
  use: {
    ...browserPreferences, baseURL, headless: true,
    trace: "retain-on-failure", screenshot: "only-on-failure",
  },
  projects: [
    { name: "chromium", testMatch: "**/*.spec.ts", testIgnore: "**/*.visual.spec.ts", use: { browserName: "chromium" } },
    { name: "webkit", testMatch: "**/*.spec.ts", testIgnore: "**/*.visual.spec.ts", use: { browserName: "webkit" } },
    { name: "visual", testMatch: "**/*.visual.spec.ts", use: { browserName: "chromium" } },
  ],
  webServer: {
    command: "bun scripts/preview.ts",
    url: `${baseURL}/health`,
    env: { TIMELY_PREVIEW_PORT: String(port), TIMELY_PREVIEW_TEST: "1" },
  },
});
