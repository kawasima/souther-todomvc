# PHP

The [todo-backend](https://www.todobackend.com/) API at `/todos`, over the TodoMVC model in
`../model`. The model is compiled by the released native backend into a shared library and a PHP
binding (namespace `Todo`), which PHP calls through FFI. The eight injected behaviors (`storeTodo`
through `deleteAllTodos`) are classes in `src/Sqlite` extending the abstract classes the binding
generates, each one SQL statement against `../model/schema.sql`. `visibleTodos` and `remainingCount`
are the compiled ones, called through `Behaviors`.

Request bodies are read by the binding's decoders for `Title` and `Position`, so an empty or
256-character title is refused by the model's invariant and answered as a 400 with the issue at its
path. An id that does not hold `TodoId`'s invariant, or that no row holds, is a 404.

## Build and run

Needs `souther` 0.4.0 on the PATH, PHP 8.2 or later with `ffi` and `pdo_sqlite`, and Composer.

    bin/build.sh
    php -d ffi.enable=1 -S localhost:8080 public/index.php

`bin/build.sh` removes `build/`, runs
`souther compile --target native --library build/lib --binding php build/binding --binding-option namespace=Todo ../model`
and `composer install`. On macOS, if the default SDK cannot link (a Command Line Tools SDK newer
than its linker fails with `tapi error: malformed file ... unknown architecture`), it sets `SDKROOT`
to the newest SDK that can.

The database is `build/todos.sqlite` unless `TODO_DATABASE` names another file. Each todo's `url`
is minted from the request's host and the id.

## What was verified

`bin/check.sh http://localhost:8080/todos` (needs `jq`) runs every case of todo-backend's
[`js/specs.js`](https://github.com/TodoBackend/todo-backend-js-spec/blob/master/js/specs.js) with
curl: GET/POST/DELETE on the root, a new todo being not completed and having a url that returns
it, navigating from the list to a todo, PATCHing title, completed and both together and seeing
them persisted, DELETE on a todo's url, and creating and PATCHing `order`. It also checks the CORS
preflight, the 400s for empty, too long and missing titles, the 404s, and two extensions outside
the contract: `?filter=All|Active|Completed`, applied by `visibleTodos`, and an
`X-Remaining-Count` header from `remainingCount`.
