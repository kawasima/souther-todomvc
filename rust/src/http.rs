//! The todo-backend routes, mounted at `/todos`, with CORS open to any origin.
//!
//! A body is read into the model's types by their own decoders (`Title::decoder`,
//! `Position::decoder`), and an id in a URL by `TodoId::new`, so what a title or an id may be is
//! said in todomvc.sou and not here. A todo is written back as the model's own encoding of it, with
//! the `url` this server mints from its id.

use std::collections::HashMap;

use axum::Router;
use axum::extract::{Path, Query, State};
use axum::http::{HeaderMap, HeaderValue, StatusCode, header};
use axum::response::{IntoResponse, Response};
use axum::routing::get;
use model::example::todomvc::{
    DeleteAllTodos, Filter, FindTodo, Position, ReadTodos, RemainingCount, RemoveTodo,
    RenameTodo, RepositionTodo, SetCompleted, StoreTodo, Title, Todo, TodoId,
    TodoOrTodoNotFound, VisibleTodos,
};
use model::{Construction, Decoding, HostError, Run};
use raoh::Issues;
use raoh::json::prelude::*;
use rusqlite::Connection;
use serde_json::json;
use tower_http::cors::{Any, CorsLayer};

use crate::db::{
    SqlDeleteAllTodos, SqlFindTodo, SqlReadTodos, SqlRemoveTodo, SqlRenameTodo,
    SqlRepositionTodo, SqlSetCompleted, SqlStoreTodo,
};
use crate::{App, Outcome::{self, Commit, Rollback}};

pub fn router(app: App) -> Router {
    let cors = CorsLayer::new()
        .allow_origin(Any)
        .allow_methods(Any)
        .allow_headers(Any)
        .expose_headers(Any);
    Router::new()
        .route("/todos", get(list).post(create).delete(delete_all))
        .route("/todos/{id}", get(show).patch(update).delete(delete_one))
        .layer(cors)
        .with_state(app)
}

/// Where this server's todos are, as the client reached it.
fn base(headers: &HeaderMap) -> String {
    let host = headers
        .get(header::HOST)
        .and_then(|it| it.to_str().ok())
        .unwrap_or("localhost:8080");
    format!("http://{host}/todos")
}

/// A todo in the model's encoding, with its `url`.
fn todo_json(todo: &Todo<'_>, base: &str) -> serde_json::Value {
    let mut encoded: serde_json::Value =
        serde_json::from_str(&todo.encode()).expect("the model encodes a todo as JSON");
    encoded["url"] = json!(format!("{base}/{}", todo.id().value()));
    encoded
}

/// `GET /todos`, or `GET /todos?filter=Active`: the todos the model's `VisibleTodos` shows for the
/// filter, and how many remain by `RemainingCount` in `X-Remaining-Count`. Neither query is in the
/// todo-backend contract; with no `filter` every todo is listed.
async fn list(
    State(app): State<App>,
    headers: HeaderMap,
    Query(query): Query<HashMap<String, String>>,
) -> Response {
    let base = base(&headers);
    app.handle(move |run, database| {
        let todos = SqlReadTodos(database).apply(run)?;
        let shown = match query.get("filter") {
            None => todos.clone(),
            Some(filter) => match Filter::decode(run, &json!(filter).to_string())?.into_result() {
                Ok(filter) => VisibleTodos(run, &todos, filter)?,
                Err(issues) => return Ok(Rollback(bad_request(&issues))),
            },
        };
        let remaining = RemainingCount(run, &todos)?;
        let body: Vec<_> = shown.iter().map(|todo| todo_json(todo, &base)).collect();
        let mut response = json_response(StatusCode::OK, &json!(body));
        response
            .headers_mut()
            .insert("x-remaining-count", HeaderValue::from(remaining));
        Ok(Rollback(response))
    })
    .await
}

/// `POST /todos` with `{"title": …, "order": …}`.
async fn create(State(app): State<App>, headers: HeaderMap, body: String) -> Response {
    let base = base(&headers);
    app.handle(move |run, database| {
        let read = Decoding::read(run, |decoding| {
            let request = object((
                field("title", Title::decoder(decoding)),
                optional_field("order", Position::decoder(decoding)),
            ));
            from_str(&request, &body)
        })?;
        let (title, order) = match read {
            Ok(arguments) => arguments,
            Err(issues) => return Ok(Rollback(bad_request(&issues))),
        };
        // todo-backend lets a client leave `order` out; the model has no default, so 0 is this
        // boundary's.
        let order = match order {
            Some(order) => order,
            None => Position::new(run, 0)?.into_result()?,
        };
        let todo = SqlStoreTodo(database).apply(run, title, order)?;
        Ok(Commit(json_response(StatusCode::CREATED, &todo_json(&todo, &base))))
    })
    .await
}

/// `DELETE /todos`: every todo, completed or not.
async fn delete_all(State(app): State<App>) -> Response {
    app.handle(move |run, database| {
        SqlDeleteAllTodos(database).apply(run)?;
        Ok(Commit(StatusCode::NO_CONTENT.into_response()))
    })
    .await
}

/// `GET /todos/{id}`
async fn show(State(app): State<App>, headers: HeaderMap, Path(id): Path<String>) -> Response {
    let base = base(&headers);
    app.handle(move |run, database| {
        Ok(match found(run, database, &id)? {
            Ok(todo) => Rollback(json_response(StatusCode::OK, &todo_json(&todo, &base))),
            Err(outcome) => outcome,
        })
    })
    .await
}

/// `PATCH /todos/{id}` with any of `title`, `completed` and `order`.
async fn update(
    State(app): State<App>,
    headers: HeaderMap,
    Path(id): Path<String>,
    body: String,
) -> Response {
    let base = base(&headers);
    app.handle(move |run, database| {
        let read = Decoding::read(run, |decoding| {
            let request = object((
                optional_field("title", Title::decoder(decoding)),
                optional_field("completed", bool()),
                optional_field("order", Position::decoder(decoding)),
            ));
            from_str(&request, &body)
        })?;
        let (title, completed, order) = match read {
            Ok(arguments) => arguments,
            Err(issues) => return Ok(Rollback(bad_request(&issues))),
        };
        let mut todo = match found(run, database, &id)? {
            Ok(todo) => todo,
            Err(outcome) => return Ok(outcome),
        };
        if let Some(title) = title {
            todo = SqlRenameTodo(database).apply(run, todo, title)?;
        }
        if let Some(completed) = completed {
            todo = SqlSetCompleted(database).apply(run, todo, completed)?;
        }
        if let Some(order) = order {
            todo = SqlRepositionTodo(database).apply(run, todo, order)?;
        }
        Ok(Commit(json_response(StatusCode::OK, &todo_json(&todo, &base))))
    })
    .await
}

/// `DELETE /todos/{id}`
async fn delete_one(State(app): State<App>, Path(id): Path<String>) -> Response {
    app.handle(move |run, database| {
        let todo = match found(run, database, &id)? {
            Ok(todo) => todo,
            Err(outcome) => return Ok(outcome),
        };
        SqlRemoveTodo(database).apply(run, todo)?;
        Ok(Commit(StatusCode::NO_CONTENT.into_response()))
    })
    .await
}

/// The todo a URL's id names, or the response for a URL that names none. Whether the number is a
/// `TodoId` at all is the model's to say.
fn found<'run>(
    run: &mut Run<'run>,
    database: &Connection,
    id: &str,
) -> Result<Result<Todo<'run>, Outcome>, HostError> {
    let Ok(number) = id.parse::<i64>() else {
        return Ok(Err(Rollback(not_found())));
    };
    let id = match TodoId::new(run, number)? {
        Construction::Value(id) => id,
        Construction::Rejected(issue) => {
            let mut issues = Issues::new();
            issues.push(issue);
            return Ok(Err(Rollback(bad_request(&issues))));
        }
    };
    Ok(match SqlFindTodo(database).apply(run, id)? {
        TodoOrTodoNotFound::Todo(todo) => Ok(todo),
        TodoOrTodoNotFound::TodoNotFound(_) => Err(Rollback(not_found())),
    })
}

fn json_response(status: StatusCode, body: &serde_json::Value) -> Response {
    (
        status,
        [(header::CONTENT_TYPE, "application/json")],
        body.to_string(),
    )
        .into_response()
}

fn bad_request(issues: &Issues) -> Response {
    json_response(
        StatusCode::BAD_REQUEST,
        &json!({ "issues": issues.to_json(), "errors": issues.flatten() }),
    )
}

fn not_found() -> Response {
    json_response(StatusCode::NOT_FOUND, &json!({ "error": "todo_not_found" }))
}

pub fn internal() -> Response {
    json_response(
        StatusCode::INTERNAL_SERVER_ERROR,
        &json!({ "error": "internal" }),
    )
}
