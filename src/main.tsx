import React from "react";
import ReactDOM from "react-dom/client";
import App from "./App";
import "./styles.css";
import "./ui/uiSounds";
import "./lib/pad";
import { applyLook } from "./lib/settings";

// Card faces are drawn to canvas textures, so the display font must be ready first.
const fontsReady = Promise.race([
  Promise.all([document.fonts.load('850 40px "Archivo Variable"'), document.fonts.load('600 16px "Archivo Variable"'), applyLook()]),
  new Promise((r) => setTimeout(r, 2500)),
]).catch(() => {});

fontsReady.then(() => {
  ReactDOM.createRoot(document.getElementById("root") as HTMLElement).render(
    <React.StrictMode>
      <App />
    </React.StrictMode>,
  );
});
