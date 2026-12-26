import { Fragment, useEffect, useState } from "react";
import type { Lang, Line } from "../logic/highlight.ts";

/** Coloring anything longer would freeze the page for a moment. */
const LONGEST = 50_000;

/** Code to read and select. It's plain text until the colors are ready, and stays plain if they can't load. */
export function Code({ text, lang, label }: { text: string; lang: Lang; label: string }) {
  const [done, setDone] = useState<{ text: string; lines: Line[] }>();
  useEffect(() => {
    if (text.length > LONGEST) return;
    let stopped = false;
    import("../logic/highlight.ts").then(({ highlight }) => highlight(text, lang)).then((lines) => { if (!stopped) setDone({ text, lines }); }, () => {});
    return () => { stopped = true; };
  }, [text, lang]);
  return (
    <pre tabIndex={0} role="region" aria-label={label}>
      {done?.text !== text ? text : done.lines.map((line, n) => (
        <Fragment key={n}>{n > 0 && "\n"}{line.map((piece, at) => <span key={at} style={{ color: piece.color }}>{piece.content}</span>)}</Fragment>
      ))}
    </pre>
  );
}
