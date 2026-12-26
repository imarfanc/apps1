import { Button } from "antd";
import { useState } from "react";
import { first, signIn, type useSession, useTell } from "../logic/session.ts";

/** What shows before there's an account to show: loading, a problem, or signing in. */
export function Welcome({ me, failed, refresh }: ReturnType<typeof useSession>) {
  if (failed && !me) return <main className="welcome"><h1>stowbird1</h1><p className="note" role="alert">{failed}</p><Button onClick={refresh}>try again</Button></main>;
  if (me === undefined) return <main className="welcome" aria-busy="true"><img src="/bird.svg" alt="" width="104" height="104" /></main>;
  return <SignIn />;
}

function SignIn() {
  const [busy, setBusy] = useState(false);
  const tell = useTell();
  const start = () => {
    setBusy(true);
    signIn().catch((error) => {
      tell(error);
      setBusy(false);
    });
  };
  return (
    <main className="welcome">
      <img src="/bird.svg" alt="" width="104" height="104" />
      <h1>stowbird1</h1>
      <p className="lead">{first.invited ? "You’re invited. Sign in with the Google account your invite was sent to." : "Private storage for files and JSON, for the apps you build."}</p>
      {first.problem && <p className="note" role="alert">{first.problem}</p>}
      <Button type="primary" size="large" loading={busy} onClick={start}>sign in with Google</Button>
      <p className="small">{first.invited ? "" : <>Invite only for now.<br /></>}A service called Shoo handles the sign-in.<br /><a href="/docs">Read the docs</a></p>
    </main>
  );
}
