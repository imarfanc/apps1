import { Button, Input, Modal } from "antd";
import { useState } from "react";
import { type AppInfo, send } from "../logic/api.ts";
import { go, useTell } from "../logic/session.ts";
import { Code } from "./Code.tsx";

/** How to make the first save, and deleting the app. */
export function Connect({ app, refresh }: { app: AppInfo; refresh: () => Promise<void> }) {
  const [open, setOpen] = useState(false);
  const [typed, setTyped] = useState("");
  const tell = useTell();
  const command = `curl -X PUT ${location.origin}/v1/bins/hello \\
  -H "Authorization: Bearer $STOWBIRD1_KEY" \\
  -H "Content-Type: application/json" \\
  -d '{"message":"hello"}'`;
  return (
    <>
      <div className="sheet pad">
        <h2>Save your first bin in {app.name}</h2>
        <ol><li><a href={`#/${app.id}/keys`}>Make a key</a> that can write.</li><li>Keep it on your server or in your terminal as <code>STOWBIRD1_KEY</code>. Never put it in a web page.</li><li>Run this.</li></ol>
        <Code text={command} lang="shellscript" label="Command" />
        <p>It appears under contents. The <a href="/docs">docs</a> cover files, browser uploads and links. There’s also an <a href="/openapi.yaml">OpenAPI file</a>.</p>
      </div>
      <div className="sheet pad">
        <h2>Delete this app</h2>
        <p>Its keys stop now. Its files and bins are erased after 7 days, and you can change your mind until then.</p>
        <Button danger onClick={() => setOpen(true)}>delete {app.name}</Button>
      </div>
      <Modal title={`Delete ${app.name}?`} open={open} onCancel={() => setOpen(false)} okText="delete" okButtonProps={{ danger: true, disabled: typed !== app.name }}
        onOk={() => send(`apps/${app.id}/delete`, { name: typed }).then(async () => { await refresh(); go(); }, tell)}>
        <p>Type <b>{app.name}</b> to confirm.</p>
        <Input value={typed} onChange={(event) => setTyped(event.target.value)} aria-label="App name" />
      </Modal>
    </>
  );
}
