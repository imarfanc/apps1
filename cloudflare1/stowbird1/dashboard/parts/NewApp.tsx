import { Button, Form, Input, Modal } from "antd";
import { useState } from "react";
import { send } from "../logic/api.ts";
import { go, useTell } from "../logic/session.ts";

export function NewApp({ open, setOpen, refresh }: { open: boolean; setOpen: (open: boolean) => void; refresh: () => Promise<void> }) {
  const [busy, setBusy] = useState(false);
  const tell = useTell();
  const create = async ({ name }: { name: string }) => {
    setBusy(true);
    try {
      const { id } = await send<{ id: string }>("apps", { name });
      await refresh();
      setOpen(false);
      go(id, "connect");
    } catch (error) {
      tell(error);
    }
    setBusy(false);
  };
  return (
    <Modal title="New app" open={open} onCancel={() => setOpen(false)} footer={null} destroyOnHidden>
      <Form layout="vertical" onFinish={create} requiredMark={false}>
        <Form.Item name="name" label="Name" rules={[{ required: true, whitespace: true, message: "Give it a name." }]}><Input autoFocus maxLength={40} placeholder="recipes" /></Form.Item>
        <Button type="primary" htmlType="submit" loading={busy}>make app</Button>
      </Form>
    </Modal>
  );
}
