# Go

A [todo-backend](https://www.todobackend.com/) server at `/todos` over `../model/todomvc.sou`,
written with `net/http` and SQLite ([modernc.org/sqlite](https://modernc.org/sqlite)).

The model is compiled by `souther compile --target native` (souther 0.4.0, native backend 0.1.0)
into a shared library and its Go binding. The eight injected behaviors are implemented in
`internal/store` against the interfaces the binding generates, and every row read back is rebuilt
through the binding's constructors. Request bodies are read with the binding's decoders
(`TitleDecoder`, `PositionDecoder`), so the title length rule and the shape of a todo come from the
model and are not written again in Go. A todo is written back as the model's own `Encode()` output
with `url` added. `GET /todos` also takes `?filter=all|active|completed`, which calls the model's
`visibleTodos`, and sends `X-Remaining-Count` from `remainingCount`; neither is in the todo-backend
contract.

## Build and run

Needs Go 1.27, a C compiler (cgo) and `souther` 0.4.0 on the PATH.

```sh
bin/build.sh                              # clean build: library, binding, build/todomvc
build/todomvc -addr localhost:8080        # serves http://localhost:8080/todos, data in build/todos.db
bin/check.sh http://localhost:8080/todos  # every case of todo-backend's specs.js, with curl and jq
```

Run the server from `go/`: it loads `build/lib/libsouther.dylib` (or `.so`) and reads the table
from `../model/schema.sql`. `-base-url` sets what todo urls start with when the server sits behind
a proxy.

On macOS, when the default SDK of the Command Line Tools cannot be linked by their own `ld`
(`tapi error: malformed file ... unknown architecture arm64e.x1-macos` with the MacOSX27.0 SDK),
`bin/build.sh` falls back to the newest SDK that links. Set `SDKROOT` to choose one yourself.

## Verified

`bin/check.sh` passes all 24 checks, covering every case in specs.js: GET, POST, DELETE on the
root, CORS headers and an `OPTIONS` preflight, a new todo not completed and with a `url` that
returns it, navigating from the list by url, PATCH of title, completed and order, persistence on
refetch, DELETE of one todo, and creating with an order. By hand: an empty, missing or 256-character
title and a non-integer order are 400 with the model's issues at their JSON path; a 255-character
title is accepted; an unknown, zero, negative or non-numeric id is 404.
