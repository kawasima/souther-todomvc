# TodoMVC in React, with the model compiled to WebAssembly

The standard TodoMVC app (Vite, React, TypeScript, `todomvc-app-css`) over `../model/todomvc.sou`.
The model is compiled by the released wasm backend and loaded with `@souther-lang/wasm` 0.1.0.

It needs `souther` 0.4.0 on the PATH (it fetches the wasm backend itself) and Node 22.18 or later.

    npm ci
    npm run build     # souther compile --target wasm, the TypeScript binding, tsc, vite build
    npm run preview   # serves dist/
    npm run dev       # compiles the model again, then starts Vite
    npm run check     # headless: loads the module in Node over a Map-backed storage

`public/todomvc.wasm` and `src/todomvc.ts` are build outputs and are not committed.

## Where each part lives

The eight behaviors with no `let` (StoreTodo through DeleteAllTodos) are answered in
`src/storage.ts` against localStorage, the way TodoMVC apps persist. They are supplied to the module
when it loads, and the UI calls them through the module (`program.call`), not directly. So the
module reads the arguments as the model's types first: an empty title or one of 256 characters is
refused by `Title`'s invariant, and the page shows the model's message. Nothing in the TypeScript
checks a title's length.

`VisibleTodos` and `RemainingCount` run in the module. The filter (All/Active/Completed from the
URL hash), the "N items left" count and which todos "Clear completed" removes all come from them.
Toggle all and Clear completed are loops of `SetCompleted` and `RemoveTodo`, since the model has no
bulk behaviors besides `DeleteAllTodos`.

What the UI decides on its own: titles are trimmed (TodoMVC's convention), the `order` of a new todo
is one past the highest, and an edit the model refuses as `too_short` destroys the todo, as TodoMVC
does for an edit to empty. Rows read back from localStorage go through the model's `Todo` decoder, so
a hand-edited row that is no Todo is dropped.

## What was verified

`npm run build` from a clean tree (no `node_modules`, `dist`, wasm or binding) passes. `npm run check`
passes 26 checks: each injected behavior through the module, both title limits refused before
storage is touched, 255 characters accepted, the three filters and the count, toggle all and clear
completed as loops, persistence across a second load over the same storage, and a corrupted row
dropped. A headless Chromium run against both `npm run preview` and `npm run dev` added, toggled,
filtered by hash, edited by double-click (Enter, Escape, over-long, empty), toggled all, cleared
completed, reloaded and destroyed, with no page errors.

## Problems found in the backend and the package

`@souther-lang/wasm` 0.1.0 calls a supplied function twice when its answer is larger than the buffer
the module offered (`reachOut` returns the length and the module reaches out again). StoreTodo with
a 255-character title stored two todos. `src/model.ts` works around it by answering a repeated call
with the same arguments, within one top-level call, from the first answer.

What a supplied function answers is not checked against the model's types. A StoreTodo answering
`{ id: 0, title: "" }` comes back as that value; one answering `{ id: 2 }` comes back with
`title: ""`; a ReadTodos list holding one invalid row comes back as `[]`, with no issue.

The generated binding puts only `VisibleTodos` and `RemainingCount` under `bound.modules`. The
injected behaviors are published and exported by the module, but are called by name through
`program.call`, so `src/model.ts` restates their signatures.
