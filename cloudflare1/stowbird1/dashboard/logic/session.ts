// Signing in, the signed-in account and the place in the address. Both dashboards use this.
import { App as Ant } from "antd";
import { useCallback, useEffect, useState } from "react";
import { load, type Me, Problem, send } from "./api.ts";

const PROBLEMS: Record<string, string> = {
  invite_only: "stowbird1 is invite only for now. Open the invite link you were sent, then sign in from there.",
  invite_gone: "That invite was used, cancelled or expired. Ask for a new one.",
  invite_other: "That invite is for a different email address. Sign in with the address it was sent to.",
  no_places: "Every place is taken. Your invite still works if one opens up.",
  unverified: "Google didn’t confirm an email address for you, so there’s nothing to match your invite to.",
  suspended: "This account is suspended. Ask the person who invited you.",
  slow_down: "Too many tries. Wait a minute, then try again.",
  old_link: "That sign-in took too long or was already used. Try again.",
  sign_in_failed: "Google sign-in didn’t finish. Try again.",
};

/** Reads and clears #invite=… or #problem=…, so neither stays in the address or the history. */
function arrival() {
  const [name, value = ""] = location.hash.slice(1).split("=");
  if (name === "invite" || name === "problem") history.replaceState(null, "", location.pathname);
  // Kept for this tab only, so a failed sign-in can be tried again.
  if (name === "invite") sessionStorage.setItem("invite", value);
  if (name === "problem" && ["invite_gone", "invite_other"].includes(value)) sessionStorage.removeItem("invite");
  return { problem: name === "problem" ? (PROBLEMS[value] ?? "Sign-in didn’t work. Try again.") : "", invited: Boolean(sessionStorage.getItem("invite")) };
}
export const first = arrival();

export function useRoute() {
  const read = () => location.hash.replace(/^#\/?/, "").split("/").map(decodeURIComponent);
  const [route, setRoute] = useState(read);
  useEffect(() => {
    const change = () => setRoute(read());
    addEventListener("hashchange", change);
    return () => removeEventListener("hashchange", change);
  }, []);
  return route;
}
export const go = (...parts: string[]) => {
  location.hash = `/${parts.join("/")}`;
};

/** The page itself never scrolls, only `main` does. A new place starts at the top, ready for the keyboard, with its tab in view. */
export function useTop(place: string) {
  useEffect(() => {
    const main = document.querySelector("main");
    main?.scrollTo({ top: 0, behavior: "instant" });
    main?.focus({ preventScroll: true });
    document.querySelector("nav a[aria-current]")?.scrollIntoView({ block: "nearest", inline: "nearest" });
  }, [place]);
}

export function useTell() {
  const { message } = Ant.useApp();
  return useCallback((error: unknown) => {
    if (!(error instanceof Problem && error.status === 401)) void message.error(error instanceof Error ? error.message : "Something went wrong.");
  }, [message]);
}

/** Goes to Google, and comes back to the dashboard it started from. */
export async function signIn() {
  const { url } = await send<{ url: string }>("login", { invite: sessionStorage.getItem("invite") ?? "", page: location.pathname.slice(1) });
  location.href = url;
}
export const signOut = () => send("logout").then(() => location.replace(location.pathname));

/** `me` is undefined while loading and null when signed out. */
export function useSession() {
  const [me, setMe] = useState<Me | null | undefined>();
  const [failed, setFailed] = useState("");

  const refresh = useCallback(async () => {
    try {
      setMe(await load<Me>("me"));
      setFailed("");
      sessionStorage.removeItem("invite");
    } catch (error) {
      if (error instanceof Problem && error.status === 401) setMe(null);
      else setFailed((error as Error).message);
    }
  }, []);
  useEffect(() => {
    void refresh();
    const out = () => setMe(null);
    addEventListener("signed-out", out);
    return () => removeEventListener("signed-out", out);
  }, [refresh]);
  return { me, failed, refresh };
}
