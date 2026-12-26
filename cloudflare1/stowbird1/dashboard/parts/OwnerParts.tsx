import { Button, Form, Input, InputNumber, Modal } from "antd";
import { type Overview, when } from "../logic/api.ts";
import { useCopy } from "../logic/copy.ts";
import type { useOwner } from "../logic/owner.ts";

type Owner = ReturnType<typeof useOwner>;

const LIMITS: [keyof Overview["limits"], string][] = [
  ["accounts", "accounts, including you"],
  ["space", "MB of space, each account"],
  ["serviceSpace", "MB of space, everyone"],
  ["items", "files and bins, each account"],
  ["serviceItems", "files and bins, everyone"],
  ["uploads", "MB uploaded a day, each account"],
  ["serviceUploads", "MB uploaded a day, everyone"],
  ["requests", "requests a day, each account"],
  ["serviceRequests", "requests a day, everyone"],
];

export function InviteForm({ invite }: Pick<Owner, "invite">) {
  const [form] = Form.useForm<{ email: string }>();
  return (
    <Form form={form} layout="inline" onFinish={({ email }) => invite(email).then((sent) => sent && form.resetFields())}>
      <Form.Item name="email" rules={[{ required: true, type: "email", message: "Type an email address." }]}><Input type="email" placeholder="their Google address" aria-label="Email address" /></Form.Item>
      <Button type="primary" htmlType="submit">make invite</Button>
    </Form>
  );
}

export function LimitsForm({ data, saveLimits }: Pick<Owner, "saveLimits"> & { data: Overview }) {
  return (
    <Form initialValues={data.limits} onFinish={saveLimits} className="limits">
      {LIMITS.map(([name, words]) => <label key={name}><Form.Item name={name} noStyle><InputNumber min={1} max={data.ceilings[name]} precision={0} /></Form.Item> {words}</label>)}
      <Button type="primary" htmlType="submit">save limits</Button>
    </Form>
  );
}

export function DailyCheck({ data }: { data: Overview }) {
  return <p className="dim">{data.check ? `Daily check, ${when(data.check.at)}: ${data.check.missing || data.check.extra ? `${data.check.missing} missing and ${data.check.extra} unexpected files in the bucket.` : "the database and the bucket agree."}` : "The first daily check hasn’t run yet."}</p>;
}

const PARTS = { database: "database", bucket: "file storage", "sign-in": "Google sign-in", other: "stowbird1 itself" };

/** Which part broke and when. Names, paths and messages are never recorded. */
export function Failures({ data }: { data: Overview }) {
  const { days, recent } = data.failures;
  const total = Object.values(days).reduce((sum, n) => sum + n, 0);
  return (
    <>
      <p>{total ? `${total.toLocaleString("en-US")} in the last 7 days.${total > recent.length ? ` These are the latest ${recent.length}.` : ""}` : "None in the last 7 days."}</p>
      {recent.length > 0 && <div className="scroll"><table><thead><tr><th>when</th><th>what broke</th><th>kind</th></tr></thead><tbody>{recent.map((one, i) => <tr key={i}><td>{when(one.at)}</td><td>{PARTS[one.part]}</td><td><code>{one.name}</code></td></tr>)}</tbody></table></div>}
      <p className="dim">This counts problems people hit that weren’t their fault. It never records file names or addresses. If the database is down, nothing can be written here.</p>
    </>
  );
}

export function InviteLink({ link, setLink }: Pick<Owner, "link" | "setLink">) {
  const copy = useCopy();
  return (
    <Modal title="Send this link" open={Boolean(link)} onCancel={() => setLink(undefined)} footer={<><Button onClick={() => copy(link!.url)}>copy</Button><Button type="primary" onClick={() => setLink(undefined)}>done</Button></>}>
      <p>It’s for {link?.email} only, and it won’t be shown again.</p>
      <pre className="secret" tabIndex={0}>{link?.url}</pre>
    </Modal>
  );
}
