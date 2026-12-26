import { App as Ant, ConfigProvider } from "antd";
import { createRoot } from "react-dom/client";
import { App } from "./App.tsx";
import "../parts/parts.css";
import "./style.css";

const font = '"Avenir Next", Avenir, "Segoe UI", system-ui, sans-serif';
createRoot(document.getElementById("root")!).render(
  <ConfigProvider theme={{ token: { colorPrimary: "#1f3a8a", colorInfo: "#1f3a8a", colorLink: "#1f3a8a", colorText: "#1b2233", borderRadius: 4, fontFamily: font, fontSize: 15 } }}>
    <Ant>
      <App />
    </Ant>
  </ConfigProvider>,
);
