import { openScene, scenes } from "../../scripts/scenes";
import { test, expect } from "./helpers";

for (const [name, scene] of Object.entries(scenes)) {
  test(name, async ({ page }) => {
    await openScene(page, scene);
    await expect(page).toHaveScreenshot(`${name}.png`);
  });
}
