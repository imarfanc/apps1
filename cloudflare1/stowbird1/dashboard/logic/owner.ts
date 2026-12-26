import { App as Ant } from "antd";
import { useCallback, useEffect, useState } from "react";
import { load, type Overview, send } from "./api.ts";
import { useTell } from "./session.ts";

export type Person = Overview["accounts"][number];

export function useOwner(refresh: () => Promise<void>) {
  const [data, setData] = useState<Overview>();
  const [link, setLink] = useState<{ email: string; url: string }>();
  const { message, modal } = Ant.useApp();
  const tell = useTell();
  const reload = useCallback(() => load<Overview>("owner").then(setData, tell), [tell]);
  useEffect(() => void reload(), [reload]);
  /** True if it worked. */
  const run = (work: Promise<unknown>) => work.then(reload).then(refresh).then(() => true, (error) => {
    tell(error);
    return false;
  });

  const pause = async () => {
    if (!data!.paused && !(await modal.confirm({ title: "Pause stowbird1?", content: "Every key, pass and link stops working for everyone until you turn it back on. Nothing is deleted.", okText: "pause", okButtonProps: { danger: true }, cancelText: "cancel" }))) return;
    await run(send("owner/pause", { on: !data!.paused }));
  };
  const invite = (email: string) => run(send<{ url: string }>("owner/invites", { email }).then(({ url }) => setLink({ email, url })));
  const cancelInvite = (id: string) => run(send(`owner/invites/${id}/cancel`));
  const suspend = (one: Person) => run(send(`owner/accounts/${one.id}/suspend`, { on: !one.suspended }));
  const saveLimits = (limits: Overview["limits"]) => run(send("owner/limits", limits).then(() => void message.success("Saved.")));
  return { data, link, setLink, pause, invite, cancelInvite, suspend, saveLimits };
}
