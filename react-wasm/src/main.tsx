import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import "todomvc-app-css/index.css";
import "./app.css";
import App from "./App.tsx";
import { loadModel } from "./model.ts";

const root = createRoot(document.getElementById("root")!);

loadModel("/todomvc.wasm", window.localStorage).then(
  (model) => root.render(
    <StrictMode>
      <App model={model} />
    </StrictMode>,
  ),
  (refused: unknown) => root.render(
    <p className="load-failed">
      The model would not load: {refused instanceof Error ? refused.message : String(refused)}
    </p>,
  ),
);
