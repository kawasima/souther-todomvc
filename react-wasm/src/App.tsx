import { useCallback, useEffect, useRef, useState } from "react";
import { messageOf, type Issue } from "@souther-lang/wasm";
import { valueOf, type Filter, type Todo, type TodoModel } from "./model.ts";

const LOCALE = navigator.language;

const ROUTES: readonly { readonly hash: string; readonly filter: Filter; readonly label: string }[] = [
  { hash: "#/", filter: "All", label: "All" },
  { hash: "#/active", filter: "Active", label: "Active" },
  { hash: "#/completed", filter: "Completed", label: "Completed" },
];

function filterOf(hash: string): Filter {
  return ROUTES.find((route) => route.hash === hash)?.filter ?? "All";
}

function said(issues: readonly Issue[]): string {
  return issues.map((issue) => messageOf(issue, LOCALE)).join("; ");
}

export default function App({ model }: { readonly model: TodoModel }) {
  const [todos, setTodos] = useState<readonly Todo[]>(() => valueOf(model.readTodos()));
  const [filter, setFilter] = useState<Filter>(() => filterOf(location.hash));
  const [draft, setDraft] = useState("");
  const [draftRefused, setDraftRefused] = useState<string | null>(null);

  useEffect(() => {
    const follow = () => setFilter(filterOf(location.hash));
    window.addEventListener("hashchange", follow);
    return () => window.removeEventListener("hashchange", follow);
  }, []);

  const refresh = useCallback(() => setTodos(valueOf(model.readTodos())), [model]);

  // Which todos show and how many remain are the model's two pure rules, run in the wasm module.
  const visible = valueOf(model.visibleTodos(todos, filter));
  const remaining = valueOf(model.remainingCount(todos));
  const completed = valueOf(model.visibleTodos(todos, "Completed"));

  function add() {
    // Trimming is TodoMVC's UI convention; whether what is left is a Title is the model's call.
    const order = todos.reduce((most, t) => (t.order >= most ? t.order + 1n : most), 0n);
    const stored = model.storeTodo(draft.trim(), order);
    if (stored.issues !== undefined) {
      setDraftRefused(said(stored.issues.list));
      return;
    }
    setDraft("");
    setDraftRefused(null);
    refresh();
  }

  // The model has no bulk "toggle all" or "clear completed": both are loops over the injected ones.
  function toggleAll(to: boolean) {
    for (const todo of todos) {
      if (todo.completed !== to) {
        valueOf(model.setCompleted(todo, to));
      }
    }
    refresh();
  }

  function clearCompleted() {
    for (const todo of completed) {
      valueOf(model.removeTodo(todo));
    }
    refresh();
  }

  return (
    <>
      <section className="todoapp">
        <header className="header">
          <h1>todos</h1>
          <input
            className="new-todo"
            placeholder="What needs to be done?"
            autoFocus
            value={draft}
            onChange={(e) => {
              setDraft(e.target.value);
              setDraftRefused(null);
            }}
            onKeyDown={(e) => {
              if (e.key === "Enter" && !e.nativeEvent.isComposing) {
                add();
              }
            }}
          />
          {draftRefused !== null && <p className="refused" role="alert">{draftRefused}</p>}
        </header>
        {todos.length > 0 && (
          <main className="main">
            <div className="toggle-all-container">
              <input
                id="toggle-all"
                className="toggle-all"
                type="checkbox"
                checked={remaining === 0n}
                onChange={() => toggleAll(remaining > 0n)}
              />
              <label className="toggle-all-label" htmlFor="toggle-all">Mark all as complete</label>
            </div>
            <ul className="todo-list">
              {visible.map((todo) => (
                <Item key={String(todo.id)} todo={todo} model={model} changed={refresh} />
              ))}
            </ul>
          </main>
        )}
        {todos.length > 0 && (
          <footer className="footer">
            <span className="todo-count">
              <strong>{String(remaining)}</strong> {remaining === 1n ? "item" : "items"} left
            </span>
            <ul className="filters">
              {ROUTES.map((route) => (
                <li key={route.hash}>
                  <a href={route.hash} className={filter === route.filter ? "selected" : undefined}>{route.label}</a>
                </li>
              ))}
            </ul>
            {completed.length > 0 && (
              <button className="clear-completed" onClick={clearCompleted}>Clear completed</button>
            )}
          </footer>
        )}
      </section>
      <footer className="info">
        <p>Double-click to edit a todo</p>
        <p>Rules compiled from <code>model/todomvc.sou</code> to WebAssembly</p>
      </footer>
    </>
  );
}

function Item({ todo, model, changed }: { readonly todo: Todo; readonly model: TodoModel; readonly changed: () => void }) {
  const [editing, setEditing] = useState(false);
  const [text, setText] = useState(todo.title);
  const [refused, setRefused] = useState<string | null>(null);
  const input = useRef<HTMLInputElement>(null);
  // Enter ends editing and then the input blurs; this keeps the second submit from running.
  const done = useRef(false);

  useEffect(() => {
    if (editing) {
      input.current?.focus();
    }
  }, [editing]);

  function submit() {
    if (done.current) {
      return;
    }
    const renamed = model.renameTodo(todo, text.trim());
    if (renamed.issues !== undefined) {
      // TodoMVC removes a todo whose title is edited away. The model is what says the empty text
      // is too short to be a Title; the UI only decides that this refusal means "destroy".
      if (renamed.issues.list.every((issue) => issue.code === "too_short")) {
        valueOf(model.removeTodo(todo));
        done.current = true;
        changed();
        return;
      }
      setRefused(said(renamed.issues.list));
      return;
    }
    done.current = true;
    setEditing(false);
    setRefused(null);
    changed();
  }

  function cancel() {
    done.current = true;
    setText(todo.title);
    setRefused(null);
    setEditing(false);
  }

  const classes = [todo.completed ? "completed" : "", editing ? "editing" : ""].filter(Boolean).join(" ");
  return (
    <li className={classes || undefined}>
      <div className="view">
        <input
          className="toggle"
          type="checkbox"
          checked={todo.completed}
          onChange={() => {
            valueOf(model.setCompleted(todo, !todo.completed));
            changed();
          }}
        />
        <label
          onDoubleClick={() => {
            done.current = false;
            setText(todo.title);
            setEditing(true);
          }}
        >
          {todo.title}
        </label>
        <button className="destroy" onClick={() => {
          valueOf(model.removeTodo(todo));
          changed();
        }} />
      </div>
      {editing && (
        <input
          ref={input}
          className="edit"
          value={text}
          onChange={(e) => {
            setText(e.target.value);
            setRefused(null);
          }}
          onBlur={submit}
          onKeyDown={(e) => {
            if (e.key === "Enter" && !e.nativeEvent.isComposing) {
              submit();
            } else if (e.key === "Escape") {
              cancel();
            }
          }}
        />
      )}
      {editing && refused !== null && <p className="refused" role="alert">{refused}</p>}
    </li>
  );
}
