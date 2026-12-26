import { Button } from "antd";
import { type Me, send, when } from "../logic/api.ts";
import { useTell } from "../logic/session.ts";

export function Notices({ me, refresh }: { me: Me; refresh: () => Promise<void> }) {
  const tell = useTell();
  return (
    <>
      {me.paused && <p className="note" role="status">stowbird1 is paused. Everything is safe, but apps and uploads don’t work until the owner turns it back on.</p>}
      {me.deleteAt && <p className="note" role="status">Your account will be erased {when(me.deleteAt)}. Its keys have stopped. <Button size="small" onClick={() => send("account/keep").then(refresh, tell)}>keep my account</Button></p>}
    </>
  );
}

/** Apps waiting to be erased, which can still be kept. */
export function Leaving({ me, refresh }: { me: Me; refresh: () => Promise<void> }) {
  const tell = useTell();
  return me.apps.filter((app) => app.deleteAt).map((app) => (
    <p className="note" key={app.id}>{app.name} will be erased {when(app.deleteAt!)}. Its keys have stopped. <Button size="small" onClick={() => send(`apps/${app.id}/keep`).then(refresh, tell)}>keep it</Button></p>
  ));
}
