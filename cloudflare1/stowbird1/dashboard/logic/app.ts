import { useCallback, useEffect, useState } from "react";
import { type AppInfo, load } from "./api.ts";
import { useTell } from "./session.ts";

/** One app's folders, keys and usage. It loads again when the view changes. */
export function useApp(id: string, view: string, refresh: () => Promise<void>) {
  const [app, setApp] = useState<AppInfo>();
  const tell = useTell();
  const reload = useCallback(async () => {
    try {
      const [next] = await Promise.all([load<AppInfo>(`apps/${id}`), refresh()]);
      setApp(next);
    } catch (error) {
      tell(error);
    }
  }, [id, refresh, tell]);
  useEffect(() => {
    load<AppInfo>(`apps/${id}`).then(setApp, tell);
  }, [id, view, tell]);
  return { app, reload };
}
