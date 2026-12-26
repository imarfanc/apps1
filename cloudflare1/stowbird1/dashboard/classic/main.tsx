import { App as Ant, ConfigProvider } from "antd";
import { createRoot } from "react-dom/client";
import { App } from "./App.tsx";
import "../parts/parts.css";
import "./style.css";

const font = 'ui-rounded, "SF Pro Rounded", system-ui, sans-serif';
createRoot(document.getElementById("root")!).render(
  <ConfigProvider theme={{ token: { colorPrimary: "#17352f", colorInfo: "#0f6b55", colorLink: "#0b5b45", colorText: "#1d2b27", borderRadius: 9, fontFamily: font, fontSize: 15 } }}>
    <Ant>
      <App />
    </Ant>
  </ConfigProvider>,
);
