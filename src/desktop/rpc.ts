import type { Action, Boot, Intent, Result, Snapshot, Surface } from "../core/protocol";

export type TimelyRPC = {
  bun: {
    requests: {
      boot: { params: undefined; response: Boot };
      dispatch: { params: Action; response: Result };
      show: { params: { surface: Surface; intent?: Intent }; response: void };
      dismiss: { params: undefined; response: void };
      copy: { params: string; response: void };
      importFile: { params: undefined; response: { csv: string } | undefined };
      exportFile: { params: undefined; response: void };
    };
    messages: Record<never, never>;
  };
  webview: {
    requests: Record<never, never>;
    messages: { snapshot: Snapshot; intent: Intent };
  };
};
