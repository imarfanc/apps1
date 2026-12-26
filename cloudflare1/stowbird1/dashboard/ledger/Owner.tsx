import { Button } from "antd";
import { plural, size, when } from "../logic/api.ts";
import { useOwner } from "../logic/owner.ts";
import { DailyCheck, Failures, InviteForm, InviteLink, LimitsForm } from "../parts/OwnerParts.tsx";

export function Owner({ refresh }: { refresh: () => Promise<void> }) {
  const owner = useOwner(refresh);
  const { data } = owner;
  if (!data) return <p className="dim" aria-busy="true">Loading…</p>;
  return (
    <>
      <div className="row"><h1>Owner</h1><Button danger={!data.paused} type={data.paused ? "primary" : "default"} onClick={owner.pause}>{data.paused ? "turn back on" : "pause everything"}</Button></div>
      <section>
        <h2>People</h2>
        <div className="scroll">
          <table className="book">
            <thead><tr><th>address</th><th className="n">files and bins</th><th className="n">space</th><th className="n">requests today</th><th><span className="unseen">actions</span></th></tr></thead>
            <tbody>
              {data.accounts.map((one) => (
                <tr key={one.id}>
                  <td>{one.email}{one.owner ? " (you)" : ""}{one.deleteAt ? <><br /><small>erased {when(one.deleteAt)}</small></> : null}</td>
                  <td className="n">{one.items.toLocaleString("en-US")}</td><td className="n">{size(one.bytes)}</td><td className="n">{one.requests.toLocaleString("en-US")}</td>
                  <td className="n">{!one.owner && <Button size="small" danger={!one.suspended} onClick={() => owner.suspend(one)}>{one.suspended ? "let back in" : "suspend"}</Button>}</td>
                </tr>
              ))}
              {data.invites.map((one) => <tr key={one.id}><td>{one.email}</td><td colSpan={3}>invited, expires {when(one.expires)}</td><td className="n"><Button size="small" onClick={() => owner.cancelInvite(one.id)}>cancel</Button></td></tr>)}
            </tbody>
            <tfoot><tr><td>{data.accounts.length} of {plural(data.limits.accounts, "account")}</td><td /><td /><td className="n">{data.today.requests.toLocaleString("en-US")}</td><td /></tr></tfoot>
          </table>
        </div>
        <p className="dim">You can see totals here, but not what anyone’s files are called or what’s in them.</p>
        <h3>Invite someone</h3>
        <p>The link works once, for seven days, and only for this address. stowbird1 doesn’t send email, so you send the link yourself.</p>
        <InviteForm invite={owner.invite} />
      </section>
      <section>
        <h2>Problems</h2>
        <Failures data={data} />
        <DailyCheck data={data} />
      </section>
      <section>
        <h2>Limits</h2>
        <p>The starting numbers are meant to stay inside Cloudflare’s free allowances, so raising them could stop the service early or cost money.</p>
        <LimitsForm data={data} saveLimits={owner.saveLimits} />
      </section>
      <InviteLink link={owner.link} setLink={owner.setLink} />
    </>
  );
}
