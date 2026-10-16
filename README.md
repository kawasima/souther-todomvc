# souther-todomvc

One TodoMVC model written in [Souther](https://souther-lang.org), with the outside built four times:
in PHP, Go and Rust on the native backend, and in React on the WebAssembly backend.

The model is `model/todomvc.sou`, copied from `todomvc` in
[souther-examples](https://github.com/souther-lang/souther-examples). It states the shape of a Todo, the
one invariant a title holds, and the two pure rules a UI needs (which todos a filter shows, how many
remain). Every read and write is an injected behavior, so each outside supplies the persistence and
calls the compiled rules rather than writing them again.

| Directory     | Backend                                   | What it is                                    |
|---------------|-------------------------------------------|-----------------------------------------------|
| `php/`        | native, PHP binding                       | [todo-backend](https://www.todobackend.com/) API on SQLite |
| `go/`         | native, Go binding                        | todo-backend API on SQLite                    |
| `rust/`       | native, Rust binding                      | todo-backend API on SQLite                    |
| `react-wasm/` | wasm, `@souther-lang/wasm`                | TodoMVC UI in the browser, on localStorage    |

The three servers share `model/schema.sql`. Each directory's README says how to build and run it.

Everything builds against released versions only: the `souther` 0.4.0 CLI, which fetches
`souther-native-compiler` 0.1.0 and `souther-wasm-compiler` 0.1.0 from Maven Central on first use.
