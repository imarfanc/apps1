import { App as Ant } from "antd";
import { useState } from "react";
import { type AppInfo, type KeyInfo, send, when } from "./api.ts";
import { useTell } from "./session.ts";

const expired = (key: KeyInfo) => key.expires !== null && key.expires <= Date.now();
export const working = (key: KeyInfo) => !key.revoked && !expired(key);
export function status(key: KeyInfo): [string, string] {
  if (key.revoked) return ["stop", "revoked"];
  if (expired(key)) return ["stop", "expired"];
  if (key.oldUntil) return ["wait", `old secret stops ${when(key.oldUntil)}`];
  if (key.expires && key.expires - Date.now() < 14 * 86_400_000) return ["wait", `expires ${when(key.expires)}`];
  return ["ok", "working"];
}

export type NewKey = { name: string; can: string[]; what: string[]; folder?: string; days: number; browser: boolean; origins?: string };

export function useKeys(app: AppInfo, reload: () => Promise<void>) {
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [made, setMade] = useState<{ name: string; secret: string }>();
  const { modal } = Ant.useApp();
  const tell = useTell();
  const count = app.keys.filter(working).length;

  const run = async (work: () => Promise<unknown>) => {
    setBusy(true);
    try {
      await work();
      await reload();
    } catch (error) {
      tell(error);
    }
    setBusy(false);
  };
  const create = (values: NewKey) => run(async () => {
    const origins = values.browser ? (values.origins ?? "").split(/[\s,]+/).filter(Boolean) : [];
    const { secret } = await send<{ secret: string }>(`apps/${app.id}/keys`, { ...values, days: values.days || null, folder: values.folder?.trim() ?? "", origins });
    setOpen(false);
    setMade({ name: values.name, secret });
  });
  const rotate = (key: KeyInfo) => run(async () => {
    const { secret } = await send<{ secret: string }>(`apps/${app.id}/keys/${key.id}/rotate`);
    setMade({ name: key.name, secret });
  });
  const revoke = async (key: KeyInfo) => {
    const sure = await modal.confirm({ title: `Revoke ${key.name}?`, content: "Anything using it fails on its next request. Its passes and links stop too. This can’t be undone.", okText: "revoke", okButtonProps: { danger: true }, cancelText: "cancel" });
    if (sure) await run(() => send(`apps/${app.id}/keys/${key.id}/revoke`));
  };
  const stopOld = (key: KeyInfo) => run(() => send(`apps/${app.id}/keys/${key.id}/stop`));
  return { open, setOpen, busy, made, setMade, count, create, rotate, revoke, stopOld };
}
