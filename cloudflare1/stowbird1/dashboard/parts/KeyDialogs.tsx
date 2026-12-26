import { Alert, Button, Checkbox, Form, Input, Modal, Select } from "antd";
import { useCopy } from "../logic/copy.ts";
import type { NewKey, useKeys } from "../logic/keys.ts";

export function KeyDialogs({ keys: { open, setOpen, busy, create, made, setMade } }: { keys: ReturnType<typeof useKeys> }) {
  return (
    <>
      <Modal title="New key" open={open} onCancel={() => setOpen(false)} footer={null} destroyOnHidden>
        <Form<NewKey> layout="vertical" onFinish={create} requiredMark={false} initialValues={{ can: ["read"], what: ["bins", "files"], days: 90, browser: false }}>
          <Form.Item name="name" label="Name" rules={[{ required: true, whitespace: true, message: "Give it a name." }]}><Input autoFocus maxLength={40} placeholder="website server" /></Form.Item>
          <Form.Item name="can" label="Can" rules={[{ required: true, message: "Choose at least one." }]}><Checkbox.Group options={["read", "write", "delete"]} /></Form.Item>
          <Form.Item name="what" label="What" rules={[{ required: true, message: "Choose at least one." }]}><Checkbox.Group options={[{ value: "files", label: "files" }, { value: "bins", label: "JSON bins" }]} /></Form.Item>
          <Form.Item name="folder" label="Folder" extra="Leave it empty for the whole app."><Input placeholder="photos" /></Form.Item>
          <Form.Item name="days" label="Expires"><Select options={[{ value: 30, label: "in 30 days" }, { value: 90, label: "in 90 days" }, { value: 365, label: "in 1 year" }, { value: 0, label: "never" }]} /></Form.Item>
          <Form.Item name="browser" valuePropName="checked" extra="Lets your server hand out short-lived passes and links with this key."><Checkbox>browser access</Checkbox></Form.Item>
          <Form.Item noStyle shouldUpdate={(a: NewKey, b: NewKey) => a.browser !== b.browser}>
            {({ getFieldValue }) => getFieldValue("browser") && <Form.Item name="origins" label="Web addresses" rules={[{ required: true, whitespace: true, message: "List at least one." }]} extra="One per line, such as https://recipes.example"><Input.TextArea autoSize={{ minRows: 2 }} spellCheck={false} /></Form.Item>}
          </Form.Item>
          <Button type="primary" htmlType="submit" loading={busy}>make key</Button>
        </Form>
      </Modal>

      <CopyKey made={made} close={() => setMade(undefined)} />
    </>
  );
}

export function CopyKey({ made, close }: { made?: { name: string; secret: string }; close: () => void }) {
  const copy = useCopy();
  return (
    <Modal centered title={<>Copy the key for <bdi style={{ overflowWrap: "anywhere" }}>{made?.name}</bdi></>} open={Boolean(made)} closable={false} mask={{ closable: false }} keyboard={false} destroyOnHidden
      footer={<><Button onClick={() => copy(made!.secret)}>copy</Button><Button type="primary" onClick={close}>I’ve saved it</Button></>}>
      <Alert type="warning" showIcon title="It won’t be shown again. Save it on your server where the app’s instructions say. Never paste it into a chat or web page." />
      <pre className="secret" tabIndex={0}>{made?.secret}</pre>
    </Modal>
  );
}
