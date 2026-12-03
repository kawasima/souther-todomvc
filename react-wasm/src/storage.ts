// The injected behaviors of todomvc.sou, answered from localStorage the way TodoMVC apps persist.
//
// This is the boundary's half: where a row lives and how an id is handed out. What a title may be,
// which todos a filter shows and how many remain are the model's, and nothing here decides them.

import type { Decoder } from "@souther-lang/wasm";
import type { Position, Removed, Supplied, Title, Todo, TodoId } from "./todomvc.ts";

/** The part of the Web Storage API used here, so a test can hand over a Map-backed fake. */
export interface KeyValue {
  getItem(key: string): string | null;
  setItem(key: string, value: string): void;
}

/** A row as JSON holds it: a bigint has no JSON form, so ids and orders are written as numbers. */
interface Row {
  readonly id: number;
  readonly title: string;
  readonly completed: boolean;
  readonly order: number;
}

const ROWS = "todos-souther-react-wasm";
const NEXT_ID = "todos-souther-react-wasm-next-id";

/**
 * What answers each behavior the model reaches out for, held in `storage`.
 *
 * `todo` is the model's decoder of a Todo. Rows read back are decoded with it, so a row someone
 * edited by hand into something that is no Todo (an empty title, an id of 0) is dropped instead of
 * handed to the model. It is a getter because the decoder exists only once the module is loaded,
 * and loading the module needs these functions first.
 */
export function localStorageTodos(storage: KeyValue, todo: () => Decoder<Todo>): Supplied {
  function rows(): Todo[] {
    let raw: unknown;
    try {
      raw = JSON.parse(storage.getItem(ROWS) ?? "[]");
    } catch {
      raw = [];
    }
    const held: Todo[] = [];
    for (const row of Array.isArray(raw) ? raw : []) {
      const read = todo().decode(row);
      if (read.issues === undefined) {
        held.push(read.value);
      } else {
        console.warn("dropped a stored row that is not a Todo", row, read.issues.list);
      }
    }
    // ORDER BY todo_order, id, as a SQL store would answer it.
    return held.sort((a, b) => (a.order === b.order ? cmp(a.id, b.id) : cmp(a.order, b.order)));
  }

  function write(todos: readonly Todo[]): void {
    const written: Row[] = todos.map((t) => ({
      id: Number(t.id), title: t.title, completed: t.completed, order: Number(t.order),
    }));
    storage.setItem(ROWS, JSON.stringify(written));
  }

  function nextId(): TodoId {
    const highest = rows().reduce((most, t) => (t.id > most ? t.id : most), 0n);
    const counted = BigInt(storage.getItem(NEXT_ID) ?? "1");
    const id = counted > highest ? counted : highest + 1n;
    storage.setItem(NEXT_ID, String(id + 1n));
    return id;
  }

  /** Replaces the row with `todo`'s id by `changed`, and answers `changed`. */
  function update(changed: Todo): Todo {
    write(rows().map((t) => (t.id === changed.id ? changed : t)));
    return changed;
  }

  const removed: Removed = {};

  return {
    "example.todomvc.StoreTodo": (title: Title, order: Position) => {
      const stored: Todo = { id: nextId(), title, completed: false, order };
      write([...rows(), stored]);
      return stored;
    },
    "example.todomvc.ReadTodos": () => rows(),
    "example.todomvc.FindTodo": (id: TodoId) => {
      const found = rows().find((t) => t.id === id);
      return found === undefined ? { type: "TodoNotFound" } : { type: "Todo", ...found };
    },
    "example.todomvc.RenameTodo": (t: Todo, title: Title) => update({ ...t, title }),
    "example.todomvc.SetCompleted": (t: Todo, completed: boolean) => update({ ...t, completed }),
    "example.todomvc.RepositionTodo": (t: Todo, order: Position) => update({ ...t, order }),
    "example.todomvc.RemoveTodo": (t: Todo) => {
      write(rows().filter((held) => held.id !== t.id));
      return removed;
    },
    "example.todomvc.DeleteAllTodos": () => {
      write([]);
      return removed;
    },
  };
}

function cmp(a: bigint, b: bigint): number {
  return a < b ? -1 : a > b ? 1 : 0;
}
