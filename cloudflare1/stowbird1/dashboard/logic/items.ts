// Finding and choosing files and bins.
import { useCallback, useEffect, useRef, useState } from "react";
import { type Item, load } from "./api.ts";
import { useTell } from "./session.ts";

export const label = (item: Item) => (item.kind === "bins" ? "json" : (/\.([a-z0-9]{1,5})$/i.exec(item.name)?.[1]?.toLowerCase() ?? "file"));
export type Pick = { kind: string; name: string };

export function useItems(app: string, reload: () => Promise<void>) {
  const [folder, setFolder] = useState<string | null>(null);
  const [find, setFind] = useState("");
  const [items, setItems] = useState<Item[]>();
  const [more, setMore] = useState(false);
  const [picked, setPicked] = useState<Pick>();
  const tell = useTell();
  const latest = useRef(0);

  const fetchItems = useCallback(async (skip: number) => {
    const turn = ++latest.current;
    const query = new URLSearchParams({ find, skip: String(skip), ...(folder === null ? {} : { folder }) });
    try {
      const page = await load<{ items: Item[]; more: boolean }>(`apps/${app}/items?${query}`);
      if (turn !== latest.current) return;
      setItems((now) => (skip ? [...(now ?? []), ...page.items] : page.items));
      setMore(page.more);
    } catch (error) {
      tell(error);
    }
  }, [app, find, folder, tell]);
  useEffect(() => {
    const timer = setTimeout(() => void fetchItems(0), find ? 250 : 0);
    return () => clearTimeout(timer);
  }, [fetchItems, find]);

  const changed = async (pick?: Pick) => {
    setPicked(pick);
    await Promise.all([fetchItems(0), reload()]);
  };
  const item = items?.find((one) => one.kind === picked?.kind && one.name === picked.name);
  const showMore = () => fetchItems(items!.length);
  return { folder, setFolder, find, setFind, items, more, showMore, item, setPicked, changed };
}
