import { Button } from "antd";
import { useState } from "react";
import { type Me, plural, size } from "../logic/api.ts";
import { useRoute, useSession, useTop } from "../logic/session.ts";
import { Account } from "../parts/Account.tsx";
import { COLORS, PLAIN } from "../parts/colors.ts";
import { AppButtons, SetupApp } from "../parts/SetupApp.tsx";
import { NewApp } from "../parts/NewApp.tsx";
import { Leaving, Notices } from "../parts/Notices.tsx";
import { Welcome } from "../parts/Welcome.tsx";
import { AppPage } from "./AppPage.tsx";
import { Owner } from "./Owner.tsx";

export function App() {
  const session = useSession();
  const [setup, setSetup] = useState(false);
  const { me, refresh } = session;
  const [page = "", view = ""] = useRoute();
  useTop(me ? `${page}/${view}` : "");
  if (!me) return <Welcome {...session} />;

  const app = me.apps.find((one) => one.id === page && !one.deleteAt);
  const tab = app ? app.id : page === "owner" && me.owner ? "owner" : page === "account" ? "account" : "";
  const total = me.used.live + me.used.trash;
  return (
    <div className="desk">
      <header>
        <a className="brand" href="#/"><img src="/bird.svg" alt="" width="36" height="36" /><b>stowbird1</b></a>
        <span className="room" title="Includes trash and old versions">{size(total)} of {size(me.limits.space)}<i><u style={{ width: `${Math.min(100, (total / me.limits.space) * 100)}%` }} /></i></span>
        <a className="face" href="#/account" aria-label={`Account, ${me.email}`} aria-current={tab === "account" ? "page" : undefined}>{me.email[0]?.toUpperCase()}</a>
      </header>
      <nav aria-label="Apps">
        <a href="#/" style={PLAIN} aria-current={tab === "" ? "page" : undefined}>all apps</a>
        {me.apps.filter((one) => !one.deleteAt).map((one) => <a key={one.id} href={`#/${one.id}/contents`} style={COLORS[one.color]} aria-current={one.id === tab ? "page" : undefined}>{one.name}</a>)}
        {me.owner && <a href="#/owner" style={PLAIN} aria-current={tab === "owner" ? "page" : undefined}>owner</a>}
      </nav>
      <main className="body" tabIndex={-1} style={app ? COLORS[app.color] : PLAIN}>
        <Notices me={me} refresh={refresh} />
        {app ? <AppPage key={app.id} id={app.id} view={view || "contents"} me={me} refresh={refresh} />
          : tab === "owner" ? <Owner refresh={refresh} />
          : tab === "account" ? <Account me={me} refresh={refresh} />
          : <Apps setup={() => setSetup(true)} me={me} refresh={refresh} />}
      </main>
      {setup && <SetupApp close={() => setSetup(false)} refresh={refresh} />}
      <footer>Want an app on one page? <a href={`/${location.hash}`}>Open the ledger</a></footer>
    </div>
  );
}

function Apps({ setup, me, refresh }: { setup: () => void; me: Me; refresh: () => Promise<void> }) {
  const [open, setOpen] = useState(false);
  const live = me.apps.filter((app) => !app.deleteAt);
  return (
    <>
      <div className="row"><h1>{live.length ? "Your apps" : "Make your first app"}</h1><AppButtons disabled={me.apps.length >= 5} setup={setup} make={() => setOpen(true)} /></div>
      {!live.length && <p>An app has its own files, bins and keys. Make one for each thing you’re building.</p>}
      <div className="cards">
        {live.map((app) => (
          <a key={app.id} href={`#/${app.id}/contents`} style={COLORS[app.color]}>
            <b>{app.name}</b><small>{plural(app.items, "item")} · {size(app.bytes)}</small><small>{plural(app.keys, "working key")}</small><small>{plural(app.requests, "request")} today</small>
          </a>
        ))}
      </div>
      <Leaving me={me} refresh={refresh} />
      <p className="dim">{me.apps.length} of 5 apps.</p>
      <NewApp open={open} setOpen={setOpen} refresh={refresh} />
    </>
  );
}
