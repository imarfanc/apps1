import { App as Ant, Button, Form, Input, Modal, Upload } from "antd";
import { useEffect, useState } from "react";
import { call, encode, load, Problem, send, size, type Trashed, when } from "../logic/api.ts";
import type { Pick } from "../logic/items.ts";
import { useTell } from "../logic/session.ts";

export type Dialog = "bin" | "file" | "trash" | undefined;
type Props = { open: boolean; app: string; close: () => void; changed: (pick?: Pick) => Promise<void> };

export function ItemDialogs({ dialog, folder, ...rest }: Omit<Props, "open"> & { dialog: Dialog; folder: string }) {
  return (
    <>
      <NewBin open={dialog === "bin"} folder={folder} {...rest} />
      <AddFiles open={dialog === "file"} folder={folder} {...rest} />
      <Trash open={dialog === "trash"} {...rest} />
    </>
  );
}

const tidyFolder = (folder: string) => folder.trim().replace(/^\/+|\/+$/g, "");

function NewBin({ open, app, folder, close, changed }: Props & { folder: string }) {
  const [busy, setBusy] = useState(false);
  const tell = useTell();
  const save = async ({ name, json }: { name: string; json: string }) => {
    const full = name.trim();
    setBusy(true);
    try {
      await call(`apps/${app}/bins/${encode(full)}`, { method: "PUT", body: json, headers: { "Content-Type": "application/json", "If-None-Match": "*" } });
      close();
      await changed({ kind: "bins", name: full });
    } catch (error) {
      tell(error);
    }
    setBusy(false);
  };
  return (
    <Modal title="New bin" open={open} onCancel={close} footer={null} destroyOnHidden>
      <Form layout="vertical" onFinish={save} requiredMark={false} initialValues={{ name: folder ? `${folder}/` : "", json: "{\n  \"message\": \"hello\"\n}" }}>
        <Form.Item name="name" label="Name" extra="Use / for a folder, as in users/mira." rules={[{ required: true, whitespace: true, message: "Give it a name." }]}><Input autoFocus /></Form.Item>
        <Form.Item name="json" label="JSON" rules={[{ validator: async (_, value: string) => { try { JSON.parse(value); } catch { throw new Error("That isn’t valid JSON."); } } }]} validateTrigger="onBlur">
          <Input.TextArea autoSize={{ minRows: 6, maxRows: 18 }} spellCheck={false} className="code" />
        </Form.Item>
        <Button type="primary" htmlType="submit" loading={busy}>save</Button>
      </Form>
    </Modal>
  );
}

function AddFiles({ open, app, folder, close, changed }: Props & { folder: string }) {
  const [place, setPlace] = useState(folder);
  const [busy, setBusy] = useState(false);
  const { message, modal } = Ant.useApp();
  const tell = useTell();
  useEffect(() => { if (open) setPlace(folder); }, [open, folder]);

  const add = async (files: File[]) => {
    setBusy(true);
    let last: string | undefined;
    for (const file of files) {
      const name = [tidyFolder(place), file.name].filter(Boolean).join("/");
      const put = (headers: Record<string, string>) => call(`apps/${app}/files/${encode(name)}`, { method: "PUT", body: file, headers: { "Content-Type": file.type || "application/octet-stream", ...headers } });
      try {
        try {
          await put({ "If-None-Match": "*" });
        } catch (error) {
          if (!(error instanceof Problem && error.status === 412)) throw error;
          if (!(await modal.confirm({ title: `Replace ${name}?`, content: "The old one stays in the trash for up to 7 days.", okText: "replace", cancelText: "skip" }))) continue;
          await put({});
        }
        last = name;
      } catch (error) {
        tell(error instanceof Problem ? new Error(`${file.name}: ${error.message}`) : error);
      }
    }
    setBusy(false);
    if (!last) return;
    void message.success("Saved.");
    close();
    await changed({ kind: "files", name: last });
  };
  return (
    <Modal title="Add files" open={open} onCancel={close} footer={null} destroyOnHidden>
      <Form layout="vertical"><Form.Item label="Folder" extra="Leave it empty for no folder."><Input value={place} onChange={(event) => setPlace(event.target.value)} placeholder="photos" /></Form.Item></Form>
      <Upload.Dragger multiple disabled={busy} showUploadList={false} beforeUpload={(file, all) => { if (file === all[0]) void add(all); return false; }}>
        <p><b>{busy ? "Saving…" : "Drop files here, or press to choose"}</b></p><p className="dim">Up to 25 MB each</p>
      </Upload.Dragger>
    </Modal>
  );
}

function Trash({ open, app, close, changed }: Props) {
  const [rows, setRows] = useState<Trashed[]>();
  const tell = useTell();
  useEffect(() => { if (open) load<Trashed[]>(`apps/${app}/trash`).then(setRows, tell); }, [open, app, tell]);
  const restore = (row: Trashed) => send(`apps/${app}/restore`, { kind: row.kind, name: row.name, version: row.etag }).then(() => { close(); return changed(row); }).catch(tell);
  return (
    <Modal title="Trash" open={open} onCancel={close} footer={null}>
      <p className="dim">Things stay here for up to 7 days. The oldest go sooner if a save needs the room.</p>
      {rows?.map((row) => <div className="line" key={`${row.kind}/${row.name}/${row.etag}`}><span><b>{row.name}</b><br /><small className="dim">{row.kind === "bins" ? "bin" : "file"} · {size(row.size)} · deleted {when(row.removed)}</small></span><Button size="small" onClick={() => restore(row)}>restore</Button></div>)}
    </Modal>
  );
}
