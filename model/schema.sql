-- The table todomvc.sou's injected behaviors read and write, in SQLite. One row per Todo: id is
-- handed out by the store and starts at 1 (TodoId's invariant), title is never empty (Title's), and
-- todo_order is todo-backend's client-settable `order` (ORDER is reserved in SQL). `url` is not a
-- column; each server mints it from the id.
CREATE TABLE IF NOT EXISTS todos (
    id         INTEGER PRIMARY KEY AUTOINCREMENT,
    title      TEXT    NOT NULL CHECK (length(title) BETWEEN 1 AND 255),
    completed  INTEGER NOT NULL DEFAULT 0,
    todo_order INTEGER NOT NULL DEFAULT 0
);
