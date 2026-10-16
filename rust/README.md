# rust

A [todo-backend](https://www.todobackend.com/) server over `../model/todomvc.sou`, written with axum
and rusqlite. The model is compiled by `souther compile --target native` into a shared library and
its Rust binding (the crate `model`, in `build/rust`), which depends on `souther-binding-runtime`
0.1 from crates.io. The library is loaded by path at startup.

The eight injected behaviors (`storeTodo` through `deleteAllTodos`) are implemented in `src/db.rs`
as the traits the binding generates, over the table in `../model/schema.sql`. A request body is
read by the binding's own decoders (`Title::decoder`, `Position::decoder`) and an id in a URL by
`TodoId::new`, so an empty or 256-character title, or `/todos/0`, is refused by the model with a
400 listing its issues. A todo is written back as `Todo::encode()` plus a `url` minted from its id.

`GET /todos?filter=Active|Completed|All` lists what the model's `visibleTodos` shows, and every
`GET /todos` answers the model's `remainingCount` in `X-Remaining-Count`. Neither is part of the
todo-backend contract; without `filter`, every todo is listed.

## Build and run

    bin/build.sh                      # clean build: souther compile, then cargo build --release
    target/release/todomvc-rust       # serves /todos on port 8080 (PORT), over build/todos.db (TODOS_DATABASE)

`bin/build.sh` needs `souther` 0.4.0 on the PATH (or `SOUTHER`). On macOS, where the newest
Command Line Tools SDK cannot be linked by its own `ld`, it falls back to the newest SDK that links
unless `SDKROOT` is set.

## What was verified

    bin/check.sh http://localhost:8080/todos

runs every case of todo-backend's
[specs.js](https://github.com/TodoBackend/todo-backend-js-spec/blob/master/js/specs.js) with curl
(GET, POST and DELETE on the root, a todo's url returned and fetched, PATCH of title, completed and
order and their persistence, DELETE of one todo, order at creation) and a CORS preflight for PATCH.
All 20 checks pass.
