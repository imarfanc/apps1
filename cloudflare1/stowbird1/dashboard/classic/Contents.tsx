import { Button, Input } from "antd";
import { useEffect, useState } from "react";
import { createPortal } from "react-dom";
import { type AppInfo, plural, size, when } from "../logic/api.ts";
import { label, useItems } from "../logic/items.ts";
import { Inspector } from "../parts/Inspector.tsx";
import { type Dialog, ItemDialogs } from "../parts/ItemDialogs.tsx";

/** Puts a view's buttons in the row beside the view names. */
export function Actions({ children }: { children: React.ReactNode }) {
  const [place, setPlace] = useState<Element | null>(null);
  useEffect(() => setPlace(document.getElementById("actions")), []);
  return place && createPortal(children, place);
}

export function Contents({ app, reload }: { app: AppInfo; reload: () => Promise<void> }) {
  const { folder, setFolder, find, setFind, items, more, showMore, item, setPicked, changed } = useItems(app.id, reload);
  const [dialog, setDialog] = useState<Dialog>();

  return (
    <>
      <Actions>
        {app.trash > 0 && <Button onClick={() => setDialog("trash")}>trash</Button>}
        <Button onClick={() => setDialog("bin")}>new bin</Button>
        <Button type="primary" onClick={() => setDialog("file")}>add files</Button>
      </Actions>
      {app.folders.length > 0 && (
        <div className="drawers" role="group" aria-label="Folders">
          {app.folders.map((one) => (
            <button key={one.name} type="button" aria-pressed={folder === one.name} onClick={() => setFolder(folder === one.name ? null : one.name)}>
              <b>{one.name || "no folder"}</b>
              <small>{[one.files && plural(one.files, "file"), one.bins && plural(one.bins, "bin"), size(one.bytes)].filter(Boolean).join(" · ")}</small>
            </button>
          ))}
        </div>
      )}
      <div className="split">
        <div className="sheet">
          {(app.items > 5 || find) && <Input allowClear placeholder="find by name" aria-label="Find by name" value={find} onChange={(event) => setFind(event.target.value)} className="find" />}
          {items?.map((one) => (
            <button key={`${one.kind}/${one.name}`} type="button" className="item" aria-pressed={one === item} onClick={() => setPicked(one)}>
              <span className={`kind ${one.kind}`}>{label(one)}</span>
              <span><b>{one.name.split("/").slice(folder ? 1 : 0).join("/")}</b><small>{size(one.size)} · by {one.by}</small></span>
              <span>{when(one.saved)}</span>
            </button>
          ))}
          {items && !items.length && <p className="dim empty">{app.items ? "Nothing matches." : "Nothing saved yet. Add a file or a bin here, or save one from your app."}</p>}
          {!items && <p className="dim empty">Loading…</p>}
          {more && <Button type="text" onClick={showMore}>show more</Button>}
        </div>
        <div className="sheet pad">
          {item ? <Inspector key={`${item.kind}/${item.name}/${item.etag}`} app={app.id} item={item} changed={changed} /> : <p className="dim">Pick something to see it here.</p>}
        </div>
      </div>
      <ItemDialogs dialog={dialog} app={app.id} folder={folder ?? ""} close={() => setDialog(undefined)} changed={changed} />
    </>
  );
}
