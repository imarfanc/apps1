import { useEffect, useState } from "react";
import type { Setup } from "../../src/routes/setup.ts";
import { call, Problem, send } from "./api.ts";
import { go, useTell } from "./session.ts";

export function useSetup(close: () => void, refresh: () => Promise<void>) {
  const [text, setText] = useState("");
  const [review, setReview] = useState<Setup>();
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [made, setMade] = useState<{ id: string; name: string; secret: string }>();
  const tell = useTell();

  const edit = (value: string) => {
    setReview(undefined);
    setError("");
    setText(value);
  };
  useEffect(() => {
    if (!text.trim()) return;
    let current = true;
    const timer = setTimeout(async () => {
      try {
        const response = await call("setup/preview", { method: "POST", headers: { "Content-Type": "application/json" }, body: text });
        const plan = await response.json() as Setup;
        if (current) setReview(plan);
      } catch (error) {
        if (current) setError(error instanceof Problem ? error.message : "Couldn’t check the setup. Try again.");
      }
    }, 300);
    return () => { current = false; clearTimeout(timer); };
  }, [text]);

  const create = async () => {
    if (!review || busy) return;
    setBusy(true);
    try {
      // Send the exact values shown, including defaults, even if the server changed since preview.
      const { id, secret } = await send<{ id: string; secret: string }>("setup", { format: "stowbird1", version: 1, ...review });
      setMade({ id, secret, name: review.key.name });
      edit("");
    } catch (error) {
      if (error instanceof Problem && error.code === "name_taken") {
        setReview(undefined);
        setError(error.message);
      } else {
        tell(error);
      }
    } finally {
      setBusy(false);
    }
  };
  const finish = async () => {
    if (!made) return;
    const id = made.id;
    setMade(undefined);
    close();
    await refresh();
    go(id, "keys");
  };
  return { text, edit, review, error, busy, create, made, finish };
}
