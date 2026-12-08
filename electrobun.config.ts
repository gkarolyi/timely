import type { ElectrobunConfig } from "electrobun";

export default {
  app: {
    name: "Timely",
    identifier: "com.gkarolyi.timely.electrobun",
    version: "0.1.0",
    urlSchemes: ["timely"],
  },
  build: {
    mainProcess: "bun",
    bun: { entrypoint: "src/desktop/index.ts" },
    views: { timely: { entrypoint: "src/ui/index.tsx", format: "iife" } },
    copy: {
      "src/ui/desktop.html": "views/timely/index.html",
      "src/ui/style.css": "views/timely/style.css",
      "src/desktop/stopwatch.png": "views/timely/stopwatch.png",
    },
    mac: { icons: "src/desktop/Timely.iconset" },
  },
  runtime: { exitOnLastWindowClosed: false },
} satisfies ElectrobunConfig;
