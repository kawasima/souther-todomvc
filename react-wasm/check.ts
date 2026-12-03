// Headless check: loads the compiled module in Node with storage.ts answering against a Map, and
// runs what the UI does through the same calls the UI makes.

import { readFileSync } from "node:fs";
import { loadModel, valueOf, type Todo } from "./src/model.ts";
import type { KeyValue } from "./src/storage.ts";

class MapStorage implements KeyValue {
  readonly map = new Map<string, string>();
  getItem(key: string) { return this.map.get(key) ?? null; }
  setItem(key: string, value: string) { this.map.set(key, value); }
}

const wasm = readFileSync("public/todomvc.wasm");
const storage = new MapStorage();
const model = await loadModel(wasm, storage);
let wrong = 0;

const shown = (v: unknown) => JSON.stringify(v, (_k, held) => (typeof held === "bigint" ? `${held}n` : held));
function same(what: string, held: unknown, wanted: unknown) {
  const ok = shown(held) === shown(wanted);
  console.log(`${ok ? "ok  " : "FAIL"} ${what}`);
  if (!ok) {
    console.log(`     answered ${shown(held)}\n     wanted   ${shown(wanted)}`);
    wrong += 1;
  }
}
const titles = (todos: readonly Todo[]) => todos.map((t) => t.title);
const read = () => valueOf(model.ReadTodos());

same("the module reaches out for the eight injected behaviors", model.bound.program.reachesOutFor.length, 8);
same("an empty store reads as no todos", read(), []);

const milk = valueOf(model.StoreTodo("Buy milk", 0n));
same("a stored todo is not done and gets id 1", milk, { id: 1n, title: "Buy milk", completed: false, order: 0n });
valueOf(model.StoreTodo("Walk the dog", 1n));
valueOf(model.StoreTodo("Pay rent", 2n));
same("three stored todos read back in order", titles(read()), ["Buy milk", "Walk the dog", "Pay rent"]);

const before = storage.getItem("todos-souther-react-wasm");
same("an empty title is refused by the model's Title",
  model.StoreTodo("", 3n).issues?.list.map((i) => [i.path.toString(), i.code]), [["/0", "too_short"]]);
same("a 256-character title is refused by the model's Title",
  model.StoreTodo("x".repeat(256), 3n).issues?.list.map((i) => [i.path.toString(), i.code]), [["/0", "too_long"]]);
same("a refused title never reaches storage", storage.getItem("todos-souther-react-wasm"), before);
same("a 255-character title is stored", valueOf(model.StoreTodo("y".repeat(255), 3n)).title.length, 255);
// @souther-lang/wasm 0.1.0 calls a supplied function a second time when its answer outgrows the
// buffer the module offered; model.ts answers that second call from the first, so one row is stored.
same("a long title is stored once, not twice", read().length, 4);

const [, dog] = read();
valueOf(model.SetCompleted(dog!, true));
same("SetCompleted sets the flag", read()[1]!.completed, true);
same("RemainingCount comes from the module", valueOf(model.RemainingCount(read())), 3n);
same("Active filter", titles(valueOf(model.VisibleTodos(read(), "Active"))).length, 3);
same("Completed filter", titles(valueOf(model.VisibleTodos(read(), "Completed"))), ["Walk the dog"]);
same("All filter", valueOf(model.VisibleTodos(read(), "All")).length, 4);

same("RenameTodo", valueOf(model.RenameTodo(read()[0]!, "Buy oat milk")).title, "Buy oat milk");
same("renaming to empty is refused (the UI then destroys the todo)",
  model.RenameTodo(read()[0]!, "").issues?.list.map((i) => i.code), ["too_short"]);
same("FindTodo finds by id", valueOf(model.FindTodo(1n)), { type: "Todo", ...read()[0]! });
same("FindTodo answers TodoNotFound", valueOf(model.FindTodo(99n)), { type: "TodoNotFound" });
same("RepositionTodo", valueOf(model.RepositionTodo(read()[0]!, 10n)).order, 10n);
same("ReadTodos sorts by order", titles(read()).at(-1), "Buy oat milk");

// Toggle all, as the UI does it: a loop of SetCompleted.
for (const t of read()) valueOf(model.SetCompleted(t, true));
same("toggle all marks everything done", valueOf(model.RemainingCount(read())), 0n);
for (const t of read()) valueOf(model.SetCompleted(t, false));
valueOf(model.SetCompleted(read()[0]!, true));

// Clear completed, as the UI does it: RemoveTodo for each todo the Completed filter shows.
for (const t of valueOf(model.VisibleTodos(read(), "Completed"))) valueOf(model.RemoveTodo(t));
same("clear completed leaves only active todos", read().length, 3);

// A reload: a second module over the same storage sees the same todos, and ids keep counting.
const reloaded = await loadModel(wasm, storage);
same("todos persist across a reload", titles(valueOf(reloaded.ReadTodos())), titles(read()));
same("ids are not reused after a removal", valueOf(reloaded.StoreTodo("New", 20n)).id, 5n);

// A row edited by hand into something that is no Todo is dropped by the model's Todo decoder.
const rows = JSON.parse(storage.getItem("todos-souther-react-wasm")!);
storage.setItem("todos-souther-react-wasm", JSON.stringify([...rows, { id: 0, title: "", completed: false, order: 0 }]));
const warn = console.warn;
console.warn = () => {};
same("a corrupted stored row is dropped, the rest still read", read().length, 4);
console.warn = warn;

valueOf(model.DeleteAllTodos());
same("DeleteAllTodos clears the store", read(), []);

console.log(wrong === 0 ? "all checks passed" : `${wrong} checks failed`);
process.exit(wrong === 0 ? 0 : 1);
