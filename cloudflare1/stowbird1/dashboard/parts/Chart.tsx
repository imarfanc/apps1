import { useState } from "react";
import { type AppInfo, type Me, size } from "../logic/api.ts";

/** Checked for color blindness, in this order. Past five, the rest are added together. */
const COLORS = ["#0f8a6d", "#e08a00", "#7a4fc0", "#c2456f", "#2f7fc4", "#7b8580"];
const day = (text: string) => new Date(`${text}T00:00Z`).toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: "UTC" });

const count = (n: number) => n.toLocaleString("en-US");

export type Amount = { label: string; value: number; of: number; text: (n: number) => string };
/** What the whole account has used. */
export const amounts = (me: Me): Amount[] => [
  { label: "space, whole account", value: me.used.live + me.used.trash, of: me.limits.space, text: size },
  { label: "requests today, whole account", value: me.used.requests, of: me.limits.requests, text: count },
  { label: "uploaded today, whole account", value: me.used.uploaded, of: me.limits.uploads, text: size },
];

/** Requests a day for the last 14 days, by key. */
export function Chart({ app }: { app: AppInfo }) {
  const [over, setOver] = useState<number>();
  const { days, series: all } = app.chart;
  const rest = all.slice(5);
  const series = rest.length > 1 ? [...all.slice(0, 5), { key: "rest", name: "others", days: days.map((_, i) => rest.reduce((sum, one) => sum + one.days[i]!, 0)) }] : all;
  const totals = days.map((_, i) => series.reduce((sum, one) => sum + one.days[i]!, 0));
  const most = Math.max(...totals, 4);
  const unit = 10 ** Math.floor(Math.log10(most / 4));
  const step = Math.max(1, [1, 2, 5, 10].map((n) => n * unit).find((n) => n * 4 >= most)!);
  const top = step * Math.ceil(most / step);
  const [W, H, L, B] = [720, 210, 46, 24];
  const slot = (W - L) / days.length;
  const y = (value: number) => 8 + (H - B - 8) * (1 - value / top);

  if (!series.length) return <p className="dim">No requests in the last 14 days. What you do in this dashboard isn’t counted here.</p>;
  return (
    <>
      <div className="legend">{series.map((one, i) => <span key={one.key} style={{ "--c": COLORS[i] } as React.CSSProperties}>{one.name}</span>)}</div>
      <div className="plot" onPointerLeave={() => setOver(undefined)}>
        <svg viewBox={`0 0 ${W} ${H}`} role="group" aria-label="Requests a day">
          {Array.from({ length: top / step + 1 }, (_, i) => i * step).map((value) => <g key={value}><path d={`M${L} ${y(value)}H${W}`} stroke="#e6dfca" /><text x={L - 8} y={y(value) + 4} textAnchor="end">{count(value)}</text></g>)}
          {days.map((date, d) => {
            let base = 0;
            const x = L + d * slot + (slot - 22) / 2;
            const last = series.findLastIndex((one) => one.days[d]);
            return (
              <g key={date}>
                {series.map((one, i) => {
                  if (!one.days[d]) return null;
                  const bottom = y(base) - (base ? 2 : 0);
                  const upper = Math.min(y((base += one.days[d]!)), bottom - 1);
                  const r = i === last ? Math.min(4, bottom - upper) : 0;
                  return <path key={one.key} fill={COLORS[i]} d={`M${x} ${bottom}V${upper + r}q0-${r} ${r}-${r}h${22 - 2 * r}q${r} 0 ${r} ${r}V${bottom}z`} />;
                })}
                {d % 2 === 1 && <text x={x + 11} y={H - 5} textAnchor="middle">{day(date)}</text>}
                <rect className="hit" x={L + d * slot} y="0" width={slot} height={H - B} tabIndex={0} role="img" aria-label={`${day(date)}: ${totals[d]} requests`} onPointerEnter={() => setOver(d)} onFocus={() => setOver(d)} onBlur={() => setOver(undefined)} />
              </g>
            );
          })}
        </svg>
        {over !== undefined && <div className="tip" style={{ left: `${Math.min(86, Math.max(14, ((L + (over + 0.5) * slot) / W) * 100))}%` }}><b>{day(days[over]!)}</b>{series.map((one) => <div key={one.key}>{one.name}: {count(one.days[over]!)}</div>)}</div>}
      </div>
      <details><summary>Show as a table</summary><div className="scroll"><table><thead><tr><th>day</th>{series.map((one) => <th key={one.key}>{one.name}</th>)}<th>total</th></tr></thead><tbody>{days.map((date, d) => <tr key={date}><td>{day(date)}</td>{series.map((one) => <td key={one.key}>{count(one.days[d]!)}</td>)}<td>{count(totals[d]!)}</td></tr>)}</tbody></table></div></details>
    </>
  );
}
