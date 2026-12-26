import { App as Ant } from "antd";

export function useCopy() {
  const { message } = Ant.useApp();
  return (value: string) => navigator.clipboard.writeText(value).then(() => void message.success("Copied."), () => void message.error("Couldn’t copy. Select it instead."));
}
