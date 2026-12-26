import type { AppInfo, Me } from "../logic/api.ts";
import { type Amount, amounts, Chart } from "../parts/Chart.tsx";

function Meter({ label, value, of, text }: Amount) {
  return <div className="sheet pad meter"><span className="dim">{label}</span><br /><b>{text(value)}</b> <span className="dim">of {text(of)}</span><i><u style={{ width: `${Math.min(100, (value / of) * 100)}%` }} /></i></div>;
}

export function Usage({ app, me }: { app: AppInfo; me: Me }) {
  return (
    <>
      <div className="meters">{amounts(me).map((one) => <Meter key={one.label} {...one} />)}</div>
      <div className="sheet pad">
        <h2>Requests a day in {app.name}, by key</h2>
        <Chart app={app} />
        <p className="dim">Days start at midnight UTC.</p>
      </div>
    </>
  );
}
