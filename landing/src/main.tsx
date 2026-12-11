import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import "react-lite-youtube-embed/dist/LiteYouTubeEmbed.css";
import "./styles.css";
import { App } from "./App";

createRoot(document.getElementById("root")!).render(
  <StrictMode>
    <App />
  </StrictMode>,
);
