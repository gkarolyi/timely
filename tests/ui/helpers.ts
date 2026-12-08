import { expect, test as base } from "@playwright/test";
import type { Page } from "@playwright/test";
import type { Fixture } from "../../scripts/fixtures";
import type { Surface } from "../../src/core/protocol";

export const test = base.extend<{ pageErrors: Error[] }>({
  pageErrors: [async ({ page }, use) => {
    const errors: Error[] = [];
    page.on("pageerror", error => errors.push(error));
    await use(errors);
    expect(errors).toEqual([]);
  }, { auto: true }],
});
export { expect };

export async function openPreview(page: Page, fixture: Fixture, surface: Surface = "journal") {
  await page.goto(`/?fixture=${fixture}&surface=${surface}`);
  await expect(page.locator("html")).toHaveAttribute("data-ready", "true");
}
