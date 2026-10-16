//! todo-backend (https://www.todobackend.com/) over model/todomvc.sou.
//!
//! `bin/build.sh` writes the library and its binding, then `target/release/todomvc-rust` serves
//! `/todos` on port 8080 (`PORT`), over the SQLite file `build/todos.db` (`TODOS_DATABASE`).

mod db;
mod http;

use std::env::consts::{DLL_PREFIX, DLL_SUFFIX};
use std::fmt::Display;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, PoisonError};

use axum::response::Response;
use model::{HostError, Library, Run};
use rusqlite::Connection;

/// The library and the database, shared by every request.
#[derive(Clone)]
pub struct App {
    library: Arc<Library>,
    // One connection, taken by one request at a time.
    database: Arc<Mutex<Connection>>,
}

/// What a request came to, and whether what it wrote is kept.
pub enum Outcome {
    Commit(Response),
    Rollback(Response),
}

impl App {
    /// The response `work` comes to, in one run of the library and one transaction.
    ///
    /// A run belongs to the thread it was opened on, so it cannot be held across an `.await`: `work`
    /// is synchronous and runs on a blocking thread. Only the `Response`, text by then, comes back.
    pub async fn handle<W>(&self, work: W) -> Response
    where
        W: for<'run> FnOnce(&mut Run<'run>, &Connection) -> Result<Outcome, HostError>
            + Send
            + 'static,
    {
        let app = self.clone();
        match tokio::task::spawn_blocking(move || app.serve(work)).await {
            Ok(response) => response,
            Err(ended) => internal(ended),
        }
    }

    fn serve<W>(&self, work: W) -> Response
    where
        W: for<'run> FnOnce(&mut Run<'run>, &Connection) -> Result<Outcome, HostError>,
    {
        let mut connection = self.database.lock().unwrap_or_else(PoisonError::into_inner);
        let transaction = match connection.transaction() {
            Ok(transaction) => transaction,
            Err(error) => return internal(error),
        };
        let answered = self.library.run(|run| work(run, &transaction));
        match answered {
            Ok(Ok(Outcome::Commit(response))) => match transaction.commit() {
                Ok(()) => response,
                Err(error) => internal(error),
            },
            Ok(Ok(Outcome::Rollback(response))) => match transaction.rollback() {
                Ok(()) => response,
                Err(error) => internal(error),
            },
            Ok(Err(failure)) => internal(failure),
            Err(already_running) => internal(already_running),
        }
    }
}

fn internal(reason: impl Display) -> Response {
    eprintln!("a request ended without an answer: {reason}");
    http::internal()
}

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let here = Path::new(env!("CARGO_MANIFEST_DIR"));
    let library_path = here
        .join("build/native")
        .join(format!("{DLL_PREFIX}souther{DLL_SUFFIX}"));
    // SAFETY: the library bin/build.sh wrote beside the binding this was compiled against.
    let library = unsafe { Library::load(&library_path) }?;

    let database = std::env::var_os("TODOS_DATABASE")
        .map_or_else(|| here.join("build/todos.db"), PathBuf::from);
    let connection = Connection::open(&database)?;
    connection.execute_batch(include_str!("../../model/schema.sql"))?;

    let app = App {
        library: Arc::new(library),
        database: Arc::new(Mutex::new(connection)),
    };
    let port = std::env::var("PORT").unwrap_or_else(|_| "8080".to_owned());
    let listener = tokio::net::TcpListener::bind(format!("0.0.0.0:{port}")).await?;
    eprintln!("serving /todos on port {port} over {}", database.display());
    axum::serve(listener, http::router(app)).await?;
    Ok(())
}
