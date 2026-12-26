import { Button, Drawer, Input } from "antd";
import { useEffect, useState } from "react";
import { type AppInfo, type Me, plural, size, when } from "../logic/api.ts";
import { useApp } from "../logic/app.ts";
import { label, useItems } from "../logic/items.ts";
import { status, useKeys, working } from "../logic/keys.ts";
import { amounts, Chart } from "../parts/Chart.tsx";
import { COLORS } from "../parts/colors.ts";
import { Connect } from "../parts/Connect.tsx";
import { Inspector } from "../parts/Inspector.tsx";
import { type Dialog, ItemDialogs } from "../parts/ItemDialogs.tsx";
import { KeyDialogs } from "../parts/KeyDialogs.tsx";

/** The same names as the other dashboard's views, so an address works in both. */
const PARTS = ["contents", "keys", "usage", "connect"];
const show = (part: string) => (part === PARTS[0] ? document.querySelector("main")?.scrollTo({ top: 0 }) : document.getElementById(part)?.scrollIntoView());

export function AppPage({ id, view, me, refresh }: { id: string; view: string; me: Me; refresh: () => Promise<void> }) {
  const { app, reload } = useApp(id, view, refresh);
  const ready = Boolean(app);
  useEffect(() => {
    if (ready) show(view);
  }, [ready, view]);
  if (!app) return <p className="dim" aria-busy="true">Loading…</p>;
  return (
    <>
      <div className="title" style={COLORS[app.color]}>
        <h1>{app.name}</h1>
        <nav aria-label="On this page">{PARTS.map((one) => <a key={one} href={`#/${id}/${one}`} onClick={() => show(one)}>{one}</a>)}</nav>
      </div>
      <Contents app={app} reload={reload} />
      <Keys app={app} reload={reload} />
      <section id="usage">
        <h2>Usage</h2>
        <dl className="amounts">{amounts(me).map(({ label: name, value, of, text }) => <div key={name}><dt>{name}</dt><dd><b>{text(value)}</b> of {text(of)}</dd></div>)}</dl>
        <h3>Requests a day in {app.name}, by key</h3>
        <Chart app={app} />
        <p className="dim">Days start at midnight UTC.</p>
      </section>
      <section id="connect"><Connect app={app} refresh={refresh} /></section>
    </>
  );
}

function Contents({ app, reload }: { app: AppInfo; reload: () => Promise<void> }) {
  const { folder, setFolder, find, setFind, items, more, showMore, item, setPicked, changed } = useItems(app.id, reload);
  const [dialog, setDialog] = useState<Dialog>();
  return (
    <section id="contents">
      <div className="row">
        <h2>Files and bins</h2>
        <span className="buttons">
          {app.trash > 0 && <Button onClick={() => setDialog("trash")}>trash</Button>}
          <Button onClick={() => setDialog("bin")}>new bin</Button>
          <Button type="primary" onClick={() => setDialog("file")}>add files</Button>
        </span>
      </div>
      <div className="filters">
        <Input allowClear placeholder="find by name" aria-label="Find by name" value={find} onChange={(event) => setFind(event.target.value)} />
        {app.folders.length > 0 && (
          <div className="chips" role="group" aria-label="Folders">
            <button type="button" aria-pressed={folder === null} onClick={() => setFolder(null)}>everything</button>
            {app.folders.map((one) => <button key={one.name} type="button" aria-pressed={folder === one.name} title={`${plural(one.files + one.bins, "item")}, ${size(one.bytes)}`} onClick={() => setFolder(one.name)}>{one.name ? `${one.name}/` : "no folder"}</button>)}
          </div>
        )}
      </div>
      <table className="book items">
        <thead><tr><th>name</th><th className="wide">type</th><th className="n">size</th><th className="wide">saved by</th><th>saved</th></tr></thead>
        <tbody>
          {items?.map((one) => (
            <tr key={`${one.kind}/${one.name}`} className={one === item ? "on" : undefined} onClick={() => setPicked(one)}>
              <td><button type="button" aria-haspopup="dialog">{one.name}</button></td>
              <td className="wide"><code>{label(one)}</code></td><td className="n">{size(one.size)}</td><td className="wide">{one.by}</td><td>{when(one.saved)}</td>
            </tr>
          ))}
        </tbody>
      </table>
      {!items ? <p className="dim">Loading…</p> : !items.length && <p className="dim">{app.items ? "Nothing matches." : "Nothing saved yet. Add a file or a bin here, or save one from your app."}</p>}
      {more && <Button onClick={showMore}>show more</Button>}
      <Drawer title={item?.kind === "bins" ? "JSON bin" : "File"} open={Boolean(item)} onClose={() => setPicked(undefined)} size="min(480px, 100vw)" className="peek">
        {item && <Inspector key={`${item.kind}/${item.name}/${item.etag}`} app={app.id} item={item} changed={changed} />}
      </Drawer>
      <ItemDialogs dialog={dialog} app={app.id} folder={folder ?? ""} close={() => setDialog(undefined)} changed={changed} />
    </section>
  );
}

function Keys({ app, reload }: { app: AppInfo; reload: () => Promise<void> }) {
  const keys = useKeys(app, reload);
  return (
    <section id="keys">
      <div className="row"><h2>Keys</h2><Button disabled={keys.count >= 5} onClick={() => keys.setOpen(true)}>new key</Button></div>
      {app.keys.length > 0 && (
        <div className="scroll">
          <table className="book keys">
            <thead><tr><th>key</th><th>can</th><th>reaches</th><th>last used</th><th>state</th><th><span className="unseen">actions</span></th></tr></thead>
            <tbody>
              {app.keys.map((key) => {
                const [tone, words] = status(key);
                return (
                  <tr key={key.id}>
                    <td><b>{key.name}</b><br /><code>stowbird1_{key.id.slice(0, 4)}…</code></td>
                    <td>{key.can.join(", ")}</td>
                    <td>{key.what.length === 2 ? "files and bins" : key.what[0]}{key.folder && <> in <code>{key.folder}/</code></>}{key.origins.length > 0 && <><br /><small title={key.origins.join("\n")}>browser access</small></>}</td>
                    <td>{key.used ? <><span className="narrow">used </span>{when(key.used)}</> : <>never<span className="narrow"> used</span></>}</td>
                    <td><span className={`chip ${tone}`}>{words}</span></td>
                    <td><span className="buttons">
                      {key.oldUntil && !key.revoked && <Button size="small" disabled={keys.busy} onClick={() => keys.stopOld(key)}>stop old now</Button>}
                      {working(key) && !key.oldUntil && <Button size="small" disabled={keys.busy} onClick={() => keys.rotate(key)} aria-label={`Rotate ${key.name}`}>rotate</Button>}
                      {working(key) && <Button size="small" danger disabled={keys.busy} onClick={() => keys.revoke(key)} aria-label={`Revoke ${key.name}`}>revoke</Button>}
                    </span></td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
      <p className="dim">{keys.count} of 5 working keys.{app.keys.length ? "" : " Give each program its own, so you can stop one without breaking the others."}</p>
      <KeyDialogs keys={keys} />
    </section>
  );
}
