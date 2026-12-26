import { Button } from "antd";
import { plural, size, when } from "../logic/api.ts";
import { useOwner } from "../logic/owner.ts";
import { DailyCheck, Failures, InviteForm, InviteLink, LimitsForm } from "../parts/OwnerParts.tsx";

export function Owner({ refresh }: { refresh: () => Promise<void> }) {
  const owner = useOwner(refresh);
  const { data } = owner;
  if (!data) return <div className="sheet pad dim">Loading…</div>;

  return (
    <>
      <div className="row"><h1>Owner</h1><Button danger={!data.paused} type={data.paused ? "primary" : "default"} onClick={owner.pause}>{data.paused ? "turn back on" : "pause everything"}</Button></div>
      <div className="sheet pad">
        <h2>Invite someone</h2>
        <p>The link works once, for seven days, and only for this address. stowbird1 doesn’t send email, so you send the link yourself.</p>
        <InviteForm invite={owner.invite} />
        {data.invites.map((one) => <div className="line" key={one.id}><span>{one.email}<br /><small className="dim">expires {when(one.expires)}</small></span><Button size="small" onClick={() => owner.cancelInvite(one.id)}>cancel</Button></div>)}
      </div>
      <div className="sheet pad">
        <h2>{data.accounts.length} of {plural(data.limits.accounts, "account")}</h2>
        {data.accounts.map((one) => (
          <div className="line" key={one.id}>
            <span>{one.email}{one.owner ? " (you)" : ""}<br /><small className="dim">{plural(one.items, "item")} · {size(one.bytes)} · {plural(one.requests, "request")} today{one.deleteAt ? ` · erased ${when(one.deleteAt)}` : ""}</small></span>
            {!one.owner && <Button size="small" danger={!one.suspended} onClick={() => owner.suspend(one)}>{one.suspended ? "let back in" : "suspend"}</Button>}
          </div>
        ))}
        <p className="dim">You can see totals here, but not what anyone’s files are called or what’s in them.</p>
      </div>
      <div className="sheet pad">
        <h2>Limits</h2>
        <p>The starting numbers are meant to stay inside Cloudflare’s free allowances, so raising them could stop the service early or cost money. Today everyone together has made {plural(data.today.requests, "request")} and uploaded {size(data.today.uploaded)}.</p>
        <LimitsForm data={data} saveLimits={owner.saveLimits} />
        <DailyCheck data={data} />
      </div>
      <div className="sheet pad">
        <h2>Problems</h2>
        <Failures data={data} />
      </div>
      <InviteLink link={owner.link} setLink={owner.setLink} />
    </>
  );
}
