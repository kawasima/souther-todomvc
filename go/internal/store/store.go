// Package store implements over SQLite the eight behaviors todomvc.sou leaves to a host. Each is a
// struct holding the transaction of the request it answers in, and implements the interface the
// binding generates for the behavior.
//
// A row meets the model where it is read: its columns are handed to the binding's constructors, so
// a row the model would not take (an empty title, an id below 1) is the implementation's failure,
// not an answer.
package store

import (
	"database/sql"
	"errors"
	"os"

	model "github.com/kawasima/souther-todomvc/go/internal/todomvc"
	"github.com/kawasima/souther-todomvc/go/internal/todomvc/example/todomvc"
)

// Install gives db the table, read from model/schema.sql, the one file every outside shares.
func Install(db *sql.DB, schemaPath string) error {
	schema, err := os.ReadFile(schemaPath)
	if err != nil {
		return err
	}
	_, err = db.Exec(string(schema))
	return err
}

// Assert that each implements the behavior the binding generates for it.
var (
	_ todomvc.StoreTodo      = StoreTodo{}
	_ todomvc.ReadTodos      = ReadTodos{}
	_ todomvc.FindTodo       = FindTodo{}
	_ todomvc.RenameTodo     = RenameTodo{}
	_ todomvc.SetCompleted   = SetCompleted{}
	_ todomvc.RepositionTodo = RepositionTodo{}
	_ todomvc.RemoveTodo     = RemoveTodo{}
	_ todomvc.DeleteAllTodos = DeleteAllTodos{}
)

const columns = "id, title, completed, todo_order"

type scanner interface{ Scan(dest ...any) error }

// todo is a row read into the model's Todo.
func todo(r *model.Run, row scanner) (todomvc.Todo, error) {
	var (
		id, order int64
		title     string
		completed bool
	)
	if err := row.Scan(&id, &title, &completed, &order); err != nil {
		return todomvc.Todo{}, err
	}
	tid, err := todomvc.NewTodoId(r, id)
	if err != nil {
		return todomvc.Todo{}, err
	}
	t, err := todomvc.NewTitle(r, title)
	if err != nil {
		return todomvc.Todo{}, err
	}
	o, err := todomvc.NewPosition(r, order)
	if err != nil {
		return todomvc.Todo{}, err
	}
	return todomvc.NewTodo(r, tid, t, completed, o)
}

// StoreTodo is the model's StoreTodo: INSERT, then the row as stored.
type StoreTodo struct{ Tx *sql.Tx }

func (s StoreTodo) Apply(r *model.Run, title todomvc.Title, order todomvc.Position) (todomvc.Todo, error) {
	return todo(r, s.Tx.QueryRow(
		"INSERT INTO todos (title, completed, todo_order) VALUES (?, 0, ?) RETURNING "+columns,
		title.Value(), order.Value()))
}

// ReadTodos is the model's ReadTodos, in order and then id.
type ReadTodos struct{ Tx *sql.Tx }

func (s ReadTodos) Apply(r *model.Run) ([]todomvc.Todo, error) {
	rows, err := s.Tx.Query("SELECT " + columns + " FROM todos ORDER BY todo_order, id")
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	todos := []todomvc.Todo{}
	for rows.Next() {
		t, err := todo(r, rows)
		if err != nil {
			return nil, err
		}
		todos = append(todos, t)
	}
	return todos, rows.Err()
}

// FindTodo is the model's FindTodo: the row with the id, or TodoNotFound.
type FindTodo struct{ Tx *sql.Tx }

func (s FindTodo) Apply(r *model.Run, id todomvc.TodoId) (todomvc.TodoOrTodoNotFound, error) {
	t, err := todo(r, s.Tx.QueryRow("SELECT "+columns+" FROM todos WHERE id = ?", id.Value()))
	if errors.Is(err, sql.ErrNoRows) {
		return todomvc.NewTodoNotFound(r)
	}
	if err != nil {
		return nil, err
	}
	return t, nil
}

// update is one column of a todo's row set, and the row as it then is.
func update(r *model.Run, tx *sql.Tx, set string, value any, t todomvc.Todo) (todomvc.Todo, error) {
	return todo(r, tx.QueryRow("UPDATE todos SET "+set+" = ? WHERE id = ? RETURNING "+columns,
		value, t.Id().Value()))
}

// RenameTodo is the model's RenameTodo.
type RenameTodo struct{ Tx *sql.Tx }

func (s RenameTodo) Apply(r *model.Run, t todomvc.Todo, title todomvc.Title) (todomvc.Todo, error) {
	return update(r, s.Tx, "title", title.Value(), t)
}

// SetCompleted is the model's SetCompleted: the value given, not a flip of the stored one.
type SetCompleted struct{ Tx *sql.Tx }

func (s SetCompleted) Apply(r *model.Run, t todomvc.Todo, completed bool) (todomvc.Todo, error) {
	return update(r, s.Tx, "completed", completed, t)
}

// RepositionTodo is the model's RepositionTodo.
type RepositionTodo struct{ Tx *sql.Tx }

func (s RepositionTodo) Apply(r *model.Run, t todomvc.Todo, order todomvc.Position) (todomvc.Todo, error) {
	return update(r, s.Tx, "todo_order", order.Value(), t)
}

// RemoveTodo is the model's RemoveTodo.
type RemoveTodo struct{ Tx *sql.Tx }

func (s RemoveTodo) Apply(r *model.Run, t todomvc.Todo) (todomvc.Removed, error) {
	if _, err := s.Tx.Exec("DELETE FROM todos WHERE id = ?", t.Id().Value()); err != nil {
		return todomvc.Removed{}, err
	}
	return todomvc.NewRemoved(r)
}

// DeleteAllTodos is the model's DeleteAllTodos: every row, completed or not.
type DeleteAllTodos struct{ Tx *sql.Tx }

func (s DeleteAllTodos) Apply(r *model.Run) (todomvc.Removed, error) {
	if _, err := s.Tx.Exec("DELETE FROM todos"); err != nil {
		return todomvc.Removed{}, err
	}
	return todomvc.NewRemoved(r)
}
