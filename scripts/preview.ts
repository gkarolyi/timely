import index from "../src/ui/index.html";
import type { Action, Boot, Intent, Surface } from "../src/core/protocol";
import { TimelyService } from "../src/core/service";
import { LedgerStore } from "../src/core/store";
import { fixtureLedger, fixtures, fixtureNow } from "./fixtures";
import type { Fixture } from "./fixtures";

// Fixtures and CSV dates on this server use the same zone as Playwright.
process.env.TZ = "UTC";
const previews = new Map<string, TimelyService>();

function preview(key: string, fixture: Fixture) {
  let service = previews.get(key);
  if (!service) {
    service = new TimelyService(new LedgerStore(fixtureLedger(fixture)), () => fixtureNow);
    previews.set(key, service);
  }
  return service;
}

export const server = Bun.serve({
  hostname: "127.0.0.1",
  port: Number(process.env.TIMELY_PREVIEW_PORT ?? 4317),
  development: process.env.TIMELY_PREVIEW_TEST !== "1" && { hmr: true, console: true },
  routes: {
    "/": index,
    "/health": () => new Response("Timely preview"),
    "/api/:fixture/:id/:operation": async request => {
      const { fixture, id, operation } = request.params;
      if (!fixtures.includes(fixture as Fixture) || !/^[a-f0-9-]{36}$/.test(id)) return new Response("Unknown preview", { status: 404 });
      const url = new URL(request.url);
      if (request.method === "POST" && request.headers.get("origin") !== url.origin) return new Response("Invalid origin", { status: 403 });
      const service = preview(`${fixture}/${id}`, fixture as Fixture);
      try {
        if (operation === "boot" && request.method === "GET") {
          const requested = url.searchParams.get("surface");
          let surface: Surface = requested === "floating" || requested === "menu" ? requested : "journal";
          let intent: Intent | undefined = url.searchParams.has("picker") ? { type: "picker" } : undefined;
          const link = url.searchParams.get("quicklink");
          const route = link ? service.follow(link) : undefined;
          if (route?.open === "picker") { surface = "menu"; intent = { type: "picker", error: route.error }; }
          if (route?.open === "journal") surface = "journal";
          if (surface === "floating") service.dispatch({ type: "preferences", patch: { floating: true } });
          return Response.json({ snapshot: service.snapshot(), surface, now: fixtureNow, intent } satisfies Boot, {
            headers: { "Cache-Control": "no-store" },
          });
        }
        if (operation === "dispatch" && request.method === "POST") return Response.json(service.dispatch(await request.json() as Action));
        if (operation === "export" && request.method === "GET") return new Response(service.export(), {
          headers: { "Content-Type": "text/csv; charset=utf-8", "Content-Disposition": 'attachment; filename="Timely-Export.csv"' },
        });
        return new Response("Unknown preview operation", { status: 404 });
      } catch (error) {
        return new Response((error as Error).message, { status: 400 });
      }
    },
  },
});

console.log(`Timely preview: ${server.url}`);
