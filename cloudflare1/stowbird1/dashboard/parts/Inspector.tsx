import { App as Ant, Button, Input } from "antd";
import { useEffect, useState } from "react";
import { call, encode, type Item, load, send, size, type Version, when } from "../logic/api.ts";
import { useCopy } from "../logic/copy.ts";
import { useTell } from "../logic/session.ts";
import { Code } from "./Code.tsx";

const PICTURES = ["image/jpeg", "image/png", "image/gif", "image/webp"];
const pretty = (text: string) => {
  try {
    return JSON.stringify(JSON.parse(text), null, 2);
  } catch {
    return text;
  }
};

/** One file or bin, with its versions. Give it a key that includes the version, so it starts again after a save. */
export function Inspector({ app, item, changed }: { app: string; item: Item; changed: (pick?: Item) => Promise<void> }) {
  const [versions, setVersions] = useState<Version[]>([]);
  const [version, setVersion] = useState(item.etag);
  const [text, setText] = useState<string>();
  const [draft, setDraft] = useState<string>();
  const [link, setLink] = useState("");
  const [busy, setBusy] = useState(false);
  const { message } = Ant.useApp();
  const copy = useCopy();
  const tell = useTell();
  const address = `apps/${app}/${item.kind}/${encode(item.name)}`;
  const isBin = item.kind === "bins";
  const old = version !== item.etag;

  useEffect(() => {
    load<Version[]>(`${address}?versions`).then(setVersions, tell);
  }, [address, tell]);
  useEffect(() => {
    if (!isBin) return;
    let stopped = false;
    call(`${address}?version=${version}`).then((response) => response.text()).then((body) => { if (!stopped) setText(pretty(body)); }, tell);
    return () => { stopped = true; };
  }, [address, isBin, version, tell]);

  const run = async (work: () => Promise<unknown>) => {
    setBusy(true);
    try {
      await work();
    } catch (error) {
      tell(error);
    }
    setBusy(false);
  };
  const saveDraft = () => run(async () => {
    try {
      JSON.parse(draft!);
    } catch (error) {
      throw new Error(`That isn’t valid JSON. ${(error as Error).message}`);
    }
    await call(address, { method: "PUT", body: draft!, headers: { "Content-Type": "application/json", "If-Match": `"${item.etag}"` } });
    await changed(item);
  });
  const restore = () => run(async () => {
    await send(`apps/${app}/restore`, { kind: item.kind, name: item.name, version });
    await changed(item);
  });
  const remove = () => run(async () => {
    await call(address, { method: "DELETE" });
    void message.success({ content: "Moved to the trash. It stays there for 7 days, unless a save needs the room." });
    await changed();
  });
  const makeLink = () => run(async () => {
    const { url } = await send<{ url: string }>(`apps/${app}/links`, { file: item.name });
    setLink(url);
  });
  const shown = versions.find((one) => one.version === version);

  return (
    <>
      <h2>{item.name}</h2>
      {versions.length > 1 && (
        <div className="chips" role="group" aria-label="Versions">
          {versions.map((one) => <button key={one.version} type="button" aria-pressed={one.version === version} onClick={() => { setVersion(one.version); setDraft(undefined); }}>{one.current ? "now" : when(one.saved)}</button>)}
        </div>
      )}
      {isBin ? draft === undefined ? <Code text={text ?? "Loading…"} lang="json" label="JSON" />
        : <Input.TextArea value={draft} onChange={(event) => setDraft(event.target.value)} autoSize={{ minRows: 6, maxRows: 18 }} spellCheck={false} className="code" aria-label="Edit JSON" />
        : PICTURES.includes(item.type) ? <img className="pic" src={`/api/${address}?version=${version}`} alt={`Preview of ${item.name}`} />
        : <p className="note">No preview for this type.</p>}
      <dl className="facts">
        <dt>size</dt><dd>{size(shown?.size ?? item.size)}</dd>
        {!isBin && <><dt>type</dt><dd>{item.type}</dd></>}
        <dt>saved</dt><dd>{new Date(shown?.saved ?? item.saved).toLocaleString("en-US", { dateStyle: "medium", timeStyle: "short" })}</dd>
        <dt>by key</dt><dd>{shown?.by ?? item.by}</dd>
      </dl>
      <div className="buttons">
        {draft !== undefined ? <><Button type="primary" loading={busy} onClick={saveDraft}>save</Button><Button onClick={() => setDraft(undefined)}>cancel</Button></>
          : old ? <Button type="primary" loading={busy} onClick={restore}>restore this version</Button>
          : <>
            {isBin && text !== undefined && <Button onClick={() => setDraft(text)}>edit</Button>}
            {isBin && text !== undefined && <Button onClick={() => copy(text)}>copy</Button>}
            {!isBin && <Button href={`/api/${address}`} download={item.name.split("/").at(-1)}>download</Button>}
            {!isBin && <Button loading={busy} onClick={makeLink}>5-minute link</Button>}
            <Button danger disabled={busy} onClick={remove}>move to trash</Button>
          </>}
      </div>
      {link && <p className="note" role="status">Anyone with this link can open the file for 5 minutes. <Button size="small" onClick={() => copy(link)}>copy</Button><br /><code>{link}</code></p>}
    </>
  );
}
