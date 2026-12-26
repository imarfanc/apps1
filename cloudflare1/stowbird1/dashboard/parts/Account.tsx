import { Button, Input, Modal } from "antd";
import { useState } from "react";
import { type Me, send, size } from "../logic/api.ts";
import { signOut, useTell } from "../logic/session.ts";

export function Account({ me, refresh }: { me: Me; refresh: () => Promise<void> }) {
  const [open, setOpen] = useState(false);
  const [typed, setTyped] = useState("");
  const tell = useTell();
  return (
    <>
      <div className="row"><h1>Account</h1><Button onClick={() => signOut().catch(tell)}>sign out</Button></div>
      <div className="sheet pad">
        <dl className="facts">
          <dt>signed in as</dt><dd>{me.email}</dd>
          <dt>space</dt><dd>{size(me.used.live)} saved, {size(me.used.trash)} in trash and old versions</dd>
          <dt>items</dt><dd>{me.used.items.toLocaleString("en-US")} of {me.limits.items.toLocaleString("en-US")}</dd>
        </dl>
        <h2>What stowbird1 knows about you</h2>
        <p>Your email address, an ID from Google sign-in, and what your apps save. The names and contents of your files aren’t written to logs.</p>
        <p>Other people here can’t see your files. The owner of the Cloudflare account could. This is a beta, so keep your own copy of anything important, and don’t store passwords, health records or payment details.</p>
        {!me.owner && !me.deleteAt && <Button danger onClick={() => setOpen(true)}>delete my account</Button>}
      </div>
      <Modal title="Delete your account?" open={open} onCancel={() => setOpen(false)} okText="delete" okButtonProps={{ danger: true, disabled: typed.trim().toLowerCase() !== me.email }}
        onOk={() => send("account/delete", { email: typed }).then(() => { setOpen(false); return refresh(); }, tell)}>
        <p>Every key stops now. Everything is erased after 7 days, and you can change your mind until then. Type <b>{me.email}</b> to confirm.</p>
        <Input value={typed} onChange={(event) => setTyped(event.target.value)} aria-label="Your email address" />
      </Modal>
    </>
  );
}
