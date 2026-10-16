//! The eight behaviors todomvc.sou leaves to a host, over the `todos` table of model/schema.sql.
//!
//! Each is a struct borrowing the connection of the request it answers in and implementing the trait
//! the binding generates for the behavior. A row is handed back to the model through `Todo`'s own
//! decoder, so the model checks `TodoId` and `Title` again where the database meets it.

use model::example::todomvc::{
    DeleteAllTodos, FindTodo, Position, ReadTodos, RemoveTodo, Removed, RenameTodo,
    RepositionTodo, SetCompleted, StoreTodo, Title, Todo, TodoId, TodoNotFound, TodoOrTodoNotFound,
};
use model::{Construction, Failure, HostError, Reading, Run};
use rusqlite::{Connection, OptionalExtension, Row};
use serde_json::json;

const COLUMNS: &str = "id, title, completed, todo_order";

/// A row as the model's `Todo`.
fn todo<'run>(run: &mut Run<'run>, row: &serde_json::Value) -> Result<Todo<'run>, HostError> {
    read(Todo::decode(run, &row.to_string()))
}

/// A row in `Todo`'s external form, under the type's field names.
fn row_json(row: &Row<'_>) -> rusqlite::Result<serde_json::Value> {
    Ok(json!({
        "id": row.get::<_, i64>(0)?,
        "title": row.get::<_, String>(1)?,
        "completed": row.get::<_, bool>(2)?,
        "order": row.get::<_, i64>(3)?,
    }))
}

/// The row with `id`, which a write just touched.
fn reread<'run>(
    connection: &Connection,
    run: &mut Run<'run>,
    id: i64,
) -> Result<Todo<'run>, HostError> {
    let row = connection.query_row(
        &format!("SELECT {COLUMNS} FROM todos WHERE id = ?1"),
        [id],
        row_json,
    )?;
    todo(run, &row)
}

/// The value a constructor made. One the model refused is the implementation's own failure.
fn made<T>(construction: Result<Construction<T>, Failure>) -> Result<T, HostError> {
    Ok(construction?.into_result()?)
}

/// The value a decoder read, on the same terms.
fn read<T>(reading: Result<Reading<T>, Failure>) -> Result<T, HostError> {
    Ok(reading?.into_result()?)
}

pub struct SqlStoreTodo<'tx>(pub &'tx Connection);

impl StoreTodo for SqlStoreTodo<'_> {
    fn apply<'run>(
        &self,
        run: &mut Run<'run>,
        title: Title<'run>,
        order: Position<'run>,
    ) -> Result<Todo<'run>, HostError> {
        self.0.execute(
            "INSERT INTO todos (title, completed, todo_order) VALUES (?1, 0, ?2)",
            (title.value(), order.value()),
        )?;
        reread(self.0, run, self.0.last_insert_rowid())
    }
}

pub struct SqlReadTodos<'tx>(pub &'tx Connection);

impl ReadTodos for SqlReadTodos<'_> {
    fn apply<'run>(&self, run: &mut Run<'run>) -> Result<Vec<Todo<'run>>, HostError> {
        let mut select = self
            .0
            .prepare(&format!("SELECT {COLUMNS} FROM todos ORDER BY todo_order, id"))?;
        let rows = select
            .query_map([], row_json)?
            .collect::<rusqlite::Result<Vec<_>>>()?;
        rows.iter().map(|row| todo(run, row)).collect()
    }
}

pub struct SqlFindTodo<'tx>(pub &'tx Connection);

impl FindTodo for SqlFindTodo<'_> {
    fn apply<'run>(
        &self,
        run: &mut Run<'run>,
        id: TodoId<'run>,
    ) -> Result<TodoOrTodoNotFound<'run>, HostError> {
        let row = self
            .0
            .query_row(
                &format!("SELECT {COLUMNS} FROM todos WHERE id = ?1"),
                [id.value()],
                row_json,
            )
            .optional()?;
        Ok(match row {
            Some(row) => TodoOrTodoNotFound::Todo(todo(run, &row)?),
            None => TodoOrTodoNotFound::TodoNotFound(made(TodoNotFound::new(run))?),
        })
    }
}

pub struct SqlRenameTodo<'tx>(pub &'tx Connection);

impl RenameTodo for SqlRenameTodo<'_> {
    fn apply<'run>(
        &self,
        run: &mut Run<'run>,
        todo: Todo<'run>,
        title: Title<'run>,
    ) -> Result<Todo<'run>, HostError> {
        let id = todo.id().value();
        self.0.execute(
            "UPDATE todos SET title = ?1 WHERE id = ?2",
            (title.value(), id),
        )?;
        reread(self.0, run, id)
    }
}

pub struct SqlSetCompleted<'tx>(pub &'tx Connection);

impl SetCompleted for SqlSetCompleted<'_> {
    fn apply<'run>(
        &self,
        run: &mut Run<'run>,
        todo: Todo<'run>,
        completed: bool,
    ) -> Result<Todo<'run>, HostError> {
        let id = todo.id().value();
        self.0.execute(
            "UPDATE todos SET completed = ?1 WHERE id = ?2",
            (completed, id),
        )?;
        reread(self.0, run, id)
    }
}

pub struct SqlRepositionTodo<'tx>(pub &'tx Connection);

impl RepositionTodo for SqlRepositionTodo<'_> {
    fn apply<'run>(
        &self,
        run: &mut Run<'run>,
        todo: Todo<'run>,
        order: Position<'run>,
    ) -> Result<Todo<'run>, HostError> {
        let id = todo.id().value();
        self.0.execute(
            "UPDATE todos SET todo_order = ?1 WHERE id = ?2",
            (order.value(), id),
        )?;
        reread(self.0, run, id)
    }
}

pub struct SqlRemoveTodo<'tx>(pub &'tx Connection);

impl RemoveTodo for SqlRemoveTodo<'_> {
    fn apply<'run>(
        &self,
        run: &mut Run<'run>,
        todo: Todo<'run>,
    ) -> Result<Removed<'run>, HostError> {
        self.0
            .execute("DELETE FROM todos WHERE id = ?1", [todo.id().value()])?;
        made(Removed::new(run))
    }
}

pub struct SqlDeleteAllTodos<'tx>(pub &'tx Connection);

impl DeleteAllTodos for SqlDeleteAllTodos<'_> {
    fn apply<'run>(&self, run: &mut Run<'run>) -> Result<Removed<'run>, HostError> {
        self.0.execute("DELETE FROM todos", [])?;
        made(Removed::new(run))
    }
}
