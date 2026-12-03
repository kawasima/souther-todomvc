// Package web is the todo-backend HTTP boundary (https://www.todobackend.com/) at /todos.
//
// Each request runs in one run of the library and one SQLite transaction. A body is read with the
// binding's decoders, so what a title or an order may be is the model's to say and is not written
// here again. A todo is written back as the model's own encoding of it, with the `url` this server
// mints from its id added.
package web

import (
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"strconv"
	"strings"

	"github.com/raoh-project/raoh-go"

	"github.com/kawasima/souther-todomvc/go/internal/store"
	model "github.com/kawasima/souther-todomvc/go/internal/todomvc"
	"github.com/kawasima/souther-todomvc/go/internal/todomvc/example/todomvc"
)

const maxBody = 1 << 20

// App is the library, the database and the public address todo urls are minted under.
type App struct {
	Library *model.Library
	DB      *sql.DB
	// BaseURL is the scheme and host todo urls start with; empty means the request's own.
	BaseURL string
}

// behaviors are the injected behaviors, implemented over one request's transaction. Nothing in the
// model requires them, so the binding gives no Bind for them, and they are called as Go values.
type behaviors struct {
	store      store.StoreTodo
	read       store.ReadTodos
	find       store.FindTodo
	rename     store.RenameTodo
	complete   store.SetCompleted
	reposition store.RepositionTodo
	remove     store.RemoveTodo
	removeAll  store.DeleteAllTodos
}

// result is what a request comes to; keep says whether its transaction is committed.
type result struct {
	status int
	body   []byte
	keep   bool
	header map[string]string
}

// clientError is a request the client got wrong: issues found in its body.
type clientError struct{ issues *raoh.Issues }

func (e *clientError) Error() string { return e.issues.Error() }

type handler func(b behaviors, r *model.Run, req *http.Request, base string) (result, error)

// Router is the todo-backend routes over app, with CORS.
func Router(app *App) http.Handler {
	mux := http.NewServeMux()
	mux.Handle("GET /todos", app.route(list))
	mux.Handle("POST /todos", app.route(create))
	mux.Handle("DELETE /todos", app.route(deleteAll))
	mux.Handle("GET /todos/{id}", app.route(get))
	mux.Handle("PATCH /todos/{id}", app.route(patch))
	mux.Handle("DELETE /todos/{id}", app.route(remove))
	return cors(mux)
}

func cors(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
		h := w.Header()
		h.Set("Access-Control-Allow-Origin", "*")
		h.Set("Access-Control-Allow-Methods", "GET, POST, PATCH, DELETE, OPTIONS")
		h.Set("Access-Control-Expose-Headers", "X-Remaining-Count")
		if asked := req.Header.Get("Access-Control-Request-Headers"); asked != "" {
			h.Set("Access-Control-Allow-Headers", asked)
		} else {
			h.Set("Access-Control-Allow-Headers", "Content-Type")
		}
		if req.Method == http.MethodOptions {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		next.ServeHTTP(w, req)
	})
}

func (a *App) route(h handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
		res := a.handle(req, h)
		for k, v := range res.header {
			w.Header().Set(k, v)
		}
		if res.body != nil {
			w.Header().Set("Content-Type", "application/json")
		}
		w.WriteHeader(res.status)
		_, _ = w.Write(res.body)
	})
}

func (a *App) handle(req *http.Request, h handler) (res result) {
	tx, err := a.DB.BeginTx(req.Context(), nil)
	if err != nil {
		return failed(err)
	}
	defer tx.Rollback()
	defer func() {
		if p := recover(); p != nil {
			res = failed(fmt.Errorf("panic: %v", p))
		}
	}()
	b := behaviors{
		store.StoreTodo{Tx: tx}, store.ReadTodos{Tx: tx}, store.FindTodo{Tx: tx},
		store.RenameTodo{Tx: tx}, store.SetCompleted{Tx: tx}, store.RepositionTodo{Tx: tx},
		store.RemoveTodo{Tx: tx}, store.DeleteAllTodos{Tx: tx},
	}
	base := a.BaseURL
	if base == "" {
		scheme := "http"
		if req.TLS != nil {
			scheme = "https"
		}
		if p := req.Header.Get("X-Forwarded-Proto"); p != "" {
			scheme = p
		}
		base = scheme + "://" + req.Host
	}
	err = a.Library.Run(func(r *model.Run) error {
		var err error
		res, err = h(b, r, req, strings.TrimSuffix(base, "/"))
		return err
	})
	if ce, ok := errors.AsType[*clientError](err); ok {
		return result{status: http.StatusBadRequest, body: issuesBody(ce.issues)}
	}
	if err != nil {
		return failed(err)
	}
	if res.keep {
		if err := tx.Commit(); err != nil {
			return failed(err)
		}
	}
	return res
}

func failed(reason error) result {
	slog.Error("a request ended without an answer", "reason", reason)
	return result{status: http.StatusInternalServerError, body: []byte(`{"error":"internal"}`)}
}

func notFound() (result, error) {
	return result{status: http.StatusNotFound, body: []byte(`{"error":"not_found"}`)}, nil
}

// list is GET /todos. ?filter=all|active|completed narrows it with the model's VisibleTodos, and
// X-Remaining-Count is the model's RemainingCount of every todo. Neither is in the todo-backend
// contract; both are there for a frontend that wants them.
func list(b behaviors, r *model.Run, req *http.Request, base string) (result, error) {
	todos, err := b.read.Apply(r)
	if err != nil {
		return result{}, err
	}
	remaining, err := todomvc.RemainingCount(r, todos)
	if err != nil {
		return result{}, err
	}
	if f := req.URL.Query().Get("filter"); f != "" {
		filter, err := filterOf(r, f)
		if err != nil {
			return result{}, err
		}
		if todos, err = todomvc.VisibleTodos(r, todos, filter); err != nil {
			return result{}, err
		}
	}
	items := make([]json.RawMessage, 0, len(todos))
	for _, t := range todos {
		items = append(items, written(t, base))
	}
	body, err := json.Marshal(items)
	if err != nil {
		return result{}, err
	}
	return result{status: http.StatusOK, body: body,
		header: map[string]string{"X-Remaining-Count": strconv.FormatInt(remaining, 10)}}, nil
}

// filterOf is ?filter= read by the model's Filter decoder, in the form the model writes a case.
func filterOf(r *model.Run, f string) (todomvc.Filter, error) {
	name := strings.ToUpper(f[:1]) + strings.ToLower(f[1:])
	text, _ := json.Marshal(name)
	filter, err := todomvc.DecodeFilter(r, text)
	if issues, ok := errors.AsType[*raoh.Issues](err); ok {
		return filter, &clientError{issues}
	}
	return filter, err
}

// create is POST /todos: {"title": …, "order"?: …}.
func create(b behaviors, r *model.Run, req *http.Request, base string) (result, error) {
	args, err := decode(req, raoh.Object(raoh.Fields().
		Field("title", todomvc.TitleDecoder(r)).
		Field("order", raoh.Optional(todomvc.PositionDecoder(r))),
	).Map(func(t todomvc.Title, o *todomvc.Position) createArgs { return createArgs{t, o} }))
	if err != nil {
		return result{}, err
	}
	order := args.order
	if order == nil {
		// The model has no default order; a todo posted without one is put at 0.
		zero, err := todomvc.NewPosition(r, 0)
		if err != nil {
			return result{}, err
		}
		order = &zero
	}
	t, err := b.store.Apply(r, args.title, *order)
	if err != nil {
		return result{}, err
	}
	return result{status: http.StatusCreated, body: written(t, base), keep: true}, nil
}

type createArgs struct {
	title todomvc.Title
	order *todomvc.Position
}

// deleteAll is DELETE /todos.
func deleteAll(b behaviors, r *model.Run, _ *http.Request, _ string) (result, error) {
	if _, err := b.removeAll.Apply(r); err != nil {
		return result{}, err
	}
	return result{status: http.StatusNoContent, keep: true}, nil
}

// found is the todo the path's {id} names, or nothing where no todo has it. An id that is not a
// number, or one the model's TodoId refuses, names no todo.
func found(b behaviors, r *model.Run, req *http.Request) (*todomvc.Todo, error) {
	n, err := strconv.ParseInt(req.PathValue("id"), 10, 64)
	if err != nil {
		return nil, nil
	}
	id, err := todomvc.NewTodoId(r, n)
	if _, ok := errors.AsType[*raoh.Issues](err); ok {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	answer, err := b.find.Apply(r, id)
	if err != nil {
		return nil, err
	}
	switch answer := answer.(type) {
	case todomvc.Todo:
		return &answer, nil
	case todomvc.TodoNotFound:
		return nil, nil
	}
	return nil, fmt.Errorf("FindTodo answered %T", answer)
}

// get is GET /todos/{id}.
func get(b behaviors, r *model.Run, req *http.Request, base string) (result, error) {
	t, err := found(b, r, req)
	if err != nil || t == nil {
		if err != nil {
			return result{}, err
		}
		return notFound()
	}
	return result{status: http.StatusOK, body: written(*t, base)}, nil
}

type patchArgs struct {
	title     *todomvc.Title
	completed *bool
	order     *todomvc.Position
}

// patch is PATCH /todos/{id}: any of title, completed and order, each set to the value given.
func patch(b behaviors, r *model.Run, req *http.Request, base string) (result, error) {
	args, err := decode(req, raoh.Object(raoh.Fields().
		Field("title", raoh.Optional(todomvc.TitleDecoder(r))).
		Field("completed", raoh.Optional(raoh.Bool())).
		Field("order", raoh.Optional(todomvc.PositionDecoder(r))),
	).Map(func(t *todomvc.Title, c *bool, o *todomvc.Position) patchArgs { return patchArgs{t, c, o} }))
	if err != nil {
		return result{}, err
	}
	found, err := found(b, r, req)
	if err != nil || found == nil {
		if err != nil {
			return result{}, err
		}
		return notFound()
	}
	t := *found
	if args.title != nil {
		if t, err = b.rename.Apply(r, t, *args.title); err != nil {
			return result{}, err
		}
	}
	if args.completed != nil {
		if t, err = b.complete.Apply(r, t, *args.completed); err != nil {
			return result{}, err
		}
	}
	if args.order != nil {
		if t, err = b.reposition.Apply(r, t, *args.order); err != nil {
			return result{}, err
		}
	}
	return result{status: http.StatusOK, body: written(t, base), keep: true}, nil
}

// remove is DELETE /todos/{id}.
func remove(b behaviors, r *model.Run, req *http.Request, _ string) (result, error) {
	t, err := found(b, r, req)
	if err != nil || t == nil {
		if err != nil {
			return result{}, err
		}
		return notFound()
	}
	if _, err := b.remove.Apply(r, *t); err != nil {
		return result{}, err
	}
	return result{status: http.StatusNoContent, keep: true}, nil
}

// decode is req's body read by d; the issues found in it are the client's.
func decode[T any](req *http.Request, d raoh.Decoder[any, T]) (T, error) {
	value, err := raoh.DecodeJSONFrom(req.Body, maxBody, d)
	if issues, ok := errors.AsType[*raoh.Issues](err); ok {
		return value, &clientError{issues}
	}
	return value, err
}

// written is the model's encoding of t with the url minted from its id.
func written(t todomvc.Todo, base string) json.RawMessage {
	var fields map[string]json.RawMessage
	if err := json.Unmarshal([]byte(t.Encode()), &fields); err != nil {
		panic(fmt.Errorf("the model encoded a Todo that is not a JSON object: %w", err))
	}
	url, _ := json.Marshal(fmt.Sprintf("%s/todos/%d", base, t.Id().Value()))
	fields["url"] = url
	body, err := json.Marshal(fields)
	if err != nil {
		panic(err)
	}
	return body
}

func issuesBody(issues *raoh.Issues) []byte {
	body, err := json.Marshal(map[string]any{
		"issues": issues.Render(raoh.English),
		"errors": issues.Flatten(raoh.English),
	})
	if err != nil {
		panic(err)
	}
	return body
}
