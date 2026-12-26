import { Button } from "antd";
import { type AppInfo, when } from "../logic/api.ts";
import { status, useKeys, working } from "../logic/keys.ts";
import { KeyDialogs } from "../parts/KeyDialogs.tsx";
import { Actions } from "./Contents.tsx";

export function Keys({ app, reload }: { app: AppInfo; reload: () => Promise<void> }) {
  const keys = useKeys(app, reload);
  const { count, busy } = keys;

  return (
    <>
      <Actions><Button type="primary" disabled={count >= 5} onClick={() => keys.setOpen(true)}>new key</Button></Actions>
      <div className="sheet">
        {app.keys.map((key) => {
          const [tone, words] = status(key);
          return (
            <div className="key" key={key.id}>
              <span><b>{key.name}</b><br /><code>stowbird1_{key.id.slice(0, 4)}…</code> <small className="dim">· {key.used ? `used ${when(key.used)}` : "never used"}</small></span>
              <span className="chips">
                {(["read", "write", "delete"] as const).map((one) => <span key={one} className={`chip${key.can.includes(one) ? "" : " off"}`}>{key.can.includes(one) ? one : <s aria-label={`can’t ${one}`}>{one}</s>}</span>)}
                <span className="chip">{key.what.length === 2 ? "files and bins" : key.what[0]}</span>
                <span className="chip">{key.folder ? `${key.folder}/` : "whole app"}</span>
                {key.origins.length > 0 && <span className="chip" title={key.origins.join("\n")}>browser access</span>}
                <span className={`chip ${tone}`}>{words}</span>
              </span>
              <span className="buttons">
                {key.oldUntil && !key.revoked && <Button size="small" disabled={busy} onClick={() => keys.stopOld(key)}>stop old now</Button>}
                {working(key) && !key.oldUntil && <Button size="small" disabled={busy} onClick={() => keys.rotate(key)} aria-label={`Rotate ${key.name}`}>rotate</Button>}
                {working(key) && <Button size="small" danger disabled={busy} onClick={() => keys.revoke(key)} aria-label={`Revoke ${key.name}`}>revoke</Button>}
              </span>
            </div>
          );
        })}
        <p className="dim empty">{count} of 5 working keys. {app.keys.length ? "Crossed-out words are things a key can’t do." : "Give each program its own, so you can stop one without breaking the others."}</p>
      </div>
      <KeyDialogs keys={keys} />
    </>
  );
}
