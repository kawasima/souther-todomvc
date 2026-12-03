// The compiled model, loaded with localStorage answering what it reaches out for.
//
// Every behavior is called through the module, the injected ones included. A call to StoreTodo goes
// into the wasm module, which reads the arguments as the model's types (so a title of 0 or 256
// characters is refused there, with the model's own issue) and only then reaches out to the
// function storage.ts supplied.
//
// The generated binding (src/todomvc.ts) offers only the behaviors with a `let` under
// `bound.modules`; the injected ones are published and exported by the module too, but have to be
// called by name through `program.call`. The signatures below restate them from todomvc.sou.

import type { Reading } from "@souther-lang/wasm";
import { localStorageTodos, type KeyValue } from "./storage.ts";
import { load, type Bound, type Filter, type Position, type Removed, type Supplied, type Todo, type TodoId } from "./todomvc.ts";

export type { Filter, Todo } from "./todomvc.ts";

export interface TodoModel {
  readonly bound: Bound;
  StoreTodo(title: string, order: Position): Reading<Todo>;
  ReadTodos(): Reading<readonly Todo[]>;
  FindTodo(id: TodoId): Reading<({ readonly type: "Todo" } & Todo) | { readonly type: "TodoNotFound" }>;
  RenameTodo(todo: Todo, title: string): Reading<Todo>;
  SetCompleted(todo: Todo, completed: boolean): Reading<Todo>;
  RepositionTodo(todo: Todo, order: Position): Reading<Todo>;
  RemoveTodo(todo: Todo): Reading<Removed>;
  DeleteAllTodos(): Reading<Removed>;
  VisibleTodos(todos: readonly Todo[], filter: Filter): Reading<readonly Todo[]>;
  RemainingCount(todos: readonly Todo[]): Reading<bigint>;
}

const M = "example.todomvc";

export async function loadModel(source: Parameters<typeof load>[0], storage: KeyValue): Promise<TodoModel> {
  let held: Bound | undefined;
  const supplied = localStorageTodos(storage, () => {
    if (held === undefined) {
      throw new Error("a stored row was read before the model was loaded");
    }
    return held.decode[M].Todo;
  });
  const once = answeredOncePerCall(supplied);
  const bound = await load(source, once.supplied);
  held = bound;
  const call = <T>(behavior: string, args: readonly unknown[]) => {
    once.reset();
    return bound.program.call<T>(`${M}.${behavior}`, args);
  };
  return {
    bound,
    StoreTodo: (title, order) => call("StoreTodo", [title, order]),
    ReadTodos: () => call("ReadTodos", []),
    FindTodo: (id) => call("FindTodo", [id]),
    RenameTodo: (todo, title) => call("RenameTodo", [todo, title]),
    SetCompleted: (todo, completed) => call("SetCompleted", [todo, completed]),
    RepositionTodo: (todo, order) => call("RepositionTodo", [todo, order]),
    RemoveTodo: (todo) => call("RemoveTodo", [todo]),
    DeleteAllTodos: () => call("DeleteAllTodos", []),
    VisibleTodos: (todos, filter) => bound.modules[M].VisibleTodos(todos, filter),
    RemainingCount: (todos) => bound.modules[M].RemainingCount(todos),
  };
}

/**
 * Works around @souther-lang/wasm 0.1.0 calling a supplied function twice when its answer does not
 * fit the buffer the module offered (`reachOut` in dist/index.js returns the length, and the module
 * reaches out again with a bigger buffer). For StoreTodo with a long title that stored the todo
 * twice. Within one top-level call, a second call of the same behavior with the same arguments is
 * answered with the first answer instead of running the side effect again.
 */
function answeredOncePerCall(supplied: Supplied): { supplied: Supplied; reset(): void } {
  let last: { readonly key: string; readonly answer: unknown } | undefined;
  const wrapped: Record<string, (...args: never[]) => unknown> = {};
  for (const [name, answer] of Object.entries(supplied)) {
    wrapped[name] = (...args: never[]) => {
      const key = name + JSON.stringify(args, (_k, v) => (typeof v === "bigint" ? `${v}n` : v));
      if (last?.key === key) {
        return last.answer;
      }
      const answered = Reflect.apply(answer, undefined, args);
      last = { key, answer: answered };
      return answered;
    };
  }
  return { supplied: wrapped as unknown as Supplied, reset: () => { last = undefined; } };
}

/** What a Reading holds, or an Error carrying what the model said instead. */
export function valueOf<T>(reading: Reading<T>): T {
  if (reading.issues !== undefined) {
    throw new Error(reading.issues.list.map((issue) => `${issue.path.toString() || "/"}: ${issue.code}`).join(", "));
  }
  return reading.value;
}
