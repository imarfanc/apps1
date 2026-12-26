import { Alert, Button, Input, Modal } from "antd";
import { useSetup } from "../logic/setup.ts";
import { CopyKey } from "./KeyDialogs.tsx";

export function AppButtons({ disabled, setup, make }: { disabled: boolean; setup: () => void; make: () => void }) {
  return (
    <div className="buttons">
      <Button disabled={disabled} onClick={setup}>Set up from JSON</Button>
      <Button type="primary" disabled={disabled} onClick={make}>new app</Button>
    </div>
  );
}

export function SetupApp({ close, refresh }: { close: () => void; refresh: () => Promise<void> }) {
  const { text, edit, review, error, busy, create, made, finish } = useSetup(close, refresh);
  const key = review?.key;
  if (made) return <CopyKey made={made} close={finish} />;
  return (
    <Modal title="Set up from JSON" centered open onCancel={close} onOk={create} okText="Create app and key"
      confirmLoading={busy} okButtonProps={{ disabled: !review }} cancelButtonProps={{ disabled: busy }}
      closable={!busy} keyboard={!busy} mask={{ closable: !busy }}>
      <div className="setup">
        <label htmlFor="setup-json">Paste the setup JSON to review it. Leave out secrets.</label>
        <Input.TextArea id="setup-json" className="code" autoFocus rows={review ? 3 : 6} spellCheck={false} autoComplete="off"
          value={text} onChange={(event) => edit(event.target.value)} disabled={busy} />
        <div aria-live="polite" tabIndex={review ? 0 : undefined} role="region" aria-label="Setup review">
          {error ? <Alert type="error" title={error} /> : key && review ? (
            <>
              {key.can.includes("delete") && <Alert type="warning" showIcon title="This key can delete the items it can access." />}
              <dl className="facts">
                <dt>New empty app</dt><dd><bdi>{review.app}</bdi></dd>
                <dt>One key</dt><dd><bdi>{key.name}</bdi></dd>
                <dt>Can</dt><dd>
                  <strong>{new Intl.ListFormat("en").format(key.can)}</strong> {key.what.map((kind) => kind === "bins" ? "JSON bins" : "files").join(" and ")}.
                  {key.can.includes("write") && " Write includes replacing items."}
                </dd>
                <dt>Access</dt><dd>{key.folder ? <>Only inside <bdi>{key.folder}/</bdi></> : <strong>Whole app, including all folders</strong>}</dd>
                <dt>Expires</dt><dd>{key.days === null ? <strong>Never</strong> : `In ${key.days} days`}</dd>
                <dt>Browser access</dt><dd>{key.origins.length ? <>
                  Can issue passes for {key.origins.join(", ")}.
                  {key.what.includes("files") && key.can.includes("read") && " Can also make file links anyone can open."}
                </> : "No passes or links"}</dd>
              </dl>
            </>
          ) : text.trim() ? "Checking setup…" : <a href="/docs#setup" target="_blank" rel="noreferrer">See the format and example</a>}
        </div>
      </div>
    </Modal>
  );
}
