// The main dashboard, at / and /ledger. Apps run down the side, and each app is one page of tables.
import { Button } from "antd";
import { useState } from "react";
import { type Me, plural, size } from "../logic/api.ts";
import { useRoute, useSession, useTop } from "../logic/session.ts";
import { Account } from "../parts/Account.tsx";
import { COLORS } from "../parts/colors.ts";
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
  const [making, setMaking] = useState(false);
  useTop(me ? page : "");
  if (!me) return <Welcome {...session} />;

  const live = me.apps.filter((one) => !one.deleteAt);
  const app = live.find((one) => one.id === page);
  const place = app ? app.id : page === "owner" && me.owner ? "owner" : page === "account" ? "account" : "";
  const here = (one: string) => (place === one ? "page" : undefined);
  const total = me.used.live + me.used.trash;
  return (
    <div className="ledger">
      <aside>
        <a className="brand" href="#/" aria-current={here("")}><img src="/bird.svg" alt="" width="30" height="30" /><b>stowbird1</b></a>
        <nav aria-label="Apps">
          {live.map((one) => <a key={one.id} href={`#/${one.id}/contents`} aria-current={here(one.id)} style={COLORS[one.color]}><i />{one.name}<small>{one.items.toLocaleString("en-US")}</small></a>)}
          <button type="button" disabled={me.apps.length >= 5} onClick={() => setMaking(true)}>new app</button>
          <button type="button" disabled={me.apps.length >= 5} onClick={() => setSetup(true)}>Set up from JSON</button>
        </nav>
        <nav aria-label="stowbird1" className="low">
          <span title="Includes trash and old versions">{size(total)} of {size(me.limits.space)}<meter value={total} max={me.limits.space} aria-label="Space used" /></span>
          {me.owner && <a href="#/owner" aria-current={here("owner")}>owner</a>}
          <a href="#/account" aria-current={here("account")}>account</a>
          <a href="/docs">docs</a>
          <a href={`/classic${location.hash}`}>classic</a>
        </nav>
      </aside>
      <main tabIndex={-1}>
        <Notices me={me} refresh={refresh} />
        {app ? <AppPage key={app.id} id={app.id} view={view || "contents"} me={me} refresh={refresh} />
          : place === "owner" ? <Owner refresh={refresh} />
          : place === "account" ? <Account me={me} refresh={refresh} />
          : <Apps setup={() => setSetup(true)} me={me} live={live} refresh={refresh} make={() => setMaking(true)} />}
      </main>
      {setup && <SetupApp close={() => setSetup(false)} refresh={refresh} />}
      <NewApp open={making} setOpen={setMaking} refresh={refresh} />
    </div>
  );
}

function Apps({ setup, me, live, refresh, make }: { setup: () => void; me: Me; live: Me["apps"]; refresh: () => Promise<void>; make: () => void }) {
  return (
    <>
      <div className="row"><h1>{live.length ? "All apps" : "Make your first app"}</h1><AppButtons disabled={me.apps.length >= 5} setup={setup} make={make} /></div>
      {!live.length ? <p>An app has its own files, bins and keys. Make one for each thing you’re building.</p> : (
        <div className="scroll">
          <table className="book">
            <thead><tr><th>app</th><th className="n">files and bins</th><th className="n">space</th><th className="n">working keys</th><th className="n">requests today</th></tr></thead>
            <tbody>{live.map((one) => <tr key={one.id}><td><a href={`#/${one.id}/contents`}>{one.name}</a></td><td className="n">{one.items.toLocaleString("en-US")}</td><td className="n">{size(one.bytes)}</td><td className="n">{one.keys}</td><td className="n">{one.requests.toLocaleString("en-US")}</td></tr>)}</tbody>
            <tfoot><tr><td>{plural(live.length, "app")}</td><td className="n">{me.used.items.toLocaleString("en-US")}</td><td className="n">{size(me.used.live)}</td><td /><td className="n">{me.used.requests.toLocaleString("en-US")}</td></tr></tfoot>
          </table>
        </div>
      )}
      <Leaving me={me} refresh={refresh} />
    </>
  );
}
