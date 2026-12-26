import type { Me } from "../logic/api.ts";
import { useApp } from "../logic/app.ts";
import { Connect } from "../parts/Connect.tsx";
import { Contents } from "./Contents.tsx";
import { Keys } from "./Keys.tsx";
import { Usage } from "./Usage.tsx";

const VIEWS = ["contents", "keys", "usage", "connect"];

export function AppPage({ id, view, me, refresh }: { id: string; view: string; me: Me; refresh: () => Promise<void> }) {
  const { app, reload } = useApp(id, view, refresh);

  return (
    <>
      <div className="views" role="group" aria-label="Views">
        {VIEWS.map((one) => <a key={one} href={`#/${id}/${one}`} aria-current={one === view ? "page" : undefined}>{one}</a>)}
        <span id="actions" />
      </div>
      {!app ? <div className="sheet pad dim" aria-busy="true">Loading…</div>
        : view === "keys" ? <Keys app={app} reload={reload} />
        : view === "usage" ? <Usage app={app} me={me} />
        : view === "connect" ? <Connect app={app} refresh={refresh} />
        : <Contents app={app} reload={reload} />}
    </>
  );
}
