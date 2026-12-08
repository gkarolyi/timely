import { Electroview } from "electrobun/view";
import type { TimelyRPC } from "../desktop/rpc";
import { mount } from "./app";

const rpc = Electroview.defineRPC<TimelyRPC>({ handlers: {} });
new Electroview({ rpc });

void mount({
  boot: () => rpc.request.boot(),
  dispatch: action => rpc.request.dispatch(action),
  show: (surface, intent) => rpc.request.show({ surface, intent }),
  dismiss: () => rpc.request.dismiss(),
  copy: text => rpc.request.copy(text),
  importFile: () => rpc.request.importFile(undefined, { maxRequestTime: Infinity }),
  exportFile: () => rpc.request.exportFile(undefined, { maxRequestTime: Infinity }),
  listen: (change, intent) => {
    rpc.addMessageListener("snapshot", change);
    rpc.addMessageListener("intent", intent);
    return () => {
      rpc.removeMessageListener("snapshot", change);
      rpc.removeMessageListener("intent", intent);
    };
  },
});
