import type { Page } from "@playwright/test";
import type { Surface } from "../src/core/protocol";
import type { Fixture } from "./fixtures";

interface Scene {
  fixture: Fixture;
  surface?: Surface;
  viewport?: { width: number; height: number };
  dark?: boolean;
  interact?(page: Page): Promise<unknown>;
}

export const scenes = {
  "overview-active": { fixture: "active" },
  "overview-dark": { fixture: "active", dark: true },
  "overview-empty": { fixture: "empty" },
  "by-day": {
    fixture: "populated",
    interact: page => page.getByRole("button", { name: "By day" }).click(),
  },
  "by-project": {
    fixture: "populated",
    async interact(page) {
      await page.getByRole("button", { name: "By project" }).click();
      await page.getByRole("main").getByRole("button", { name: "Studio website" }).click();
    },
  },
  "compact-editor": {
    fixture: "populated", viewport: { width: 480, height: 760 },
    async interact(page) {
      await page.getByRole("button", { name: "Show sidebar" }).click();
      await page.getByRole("button", { name: "By day" }).click();
      await page.getByRole("button", { name: /Responsive layouts/ }).click();
      await page.getByRole("dialog", { name: "Edit Session" }).waitFor();
    },
  },
  "project-picker": {
    fixture: "active",
    async interact(page) {
      await page.getByRole("button", { name: "Choose project", exact: true }).click();
      await page.getByRole("combobox", { name: "Find or create a project" }).fill("res");
    },
  },
  "menu-active": { fixture: "active", surface: "menu", viewport: { width: 365, height: 480 } },
  "menu-idle": { fixture: "populated", surface: "menu", viewport: { width: 365, height: 480 } },
  "floating-active": { fixture: "active", surface: "floating", viewport: { width: 330, height: 156 } },
} satisfies Record<string, Scene>;

export const viewport = { width: 1120, height: 780 };
export const browserPreferences = {
  viewport, deviceScaleFactor: 1, locale: "en-US", timezoneId: "UTC",
  colorScheme: "light", reducedMotion: "reduce",
} as const;

export async function openScene(page: Page, scene: Scene) {
  if (scene.viewport) await page.setViewportSize(scene.viewport);
  if (scene.dark) await page.emulateMedia({ colorScheme: "dark" });
  await page.goto(`/?fixture=${scene.fixture}&surface=${scene.surface ?? "journal"}`);
  await page.locator("html[data-ready=true]").waitFor({ state: "attached" });
  await scene.interact?.(page);
  await page.evaluate(() => document.fonts.ready.then(() => undefined));
}
