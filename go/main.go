// Command todomvc serves the todo-backend API at /todos over model/todomvc.sou, once bin/build.sh
// has written the library and its binding. Run from go/:
//
//	build/todomvc [-addr localhost:8080] [-db build/todos.db] [-library build/lib] [-schema ../model/schema.sql] [-base-url URL]
package main

import (
	"context"
	"database/sql"
	"errors"
	"flag"
	"log"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"runtime"
	"time"

	_ "modernc.org/sqlite"

	"github.com/kawasima/souther-todomvc/go/internal/store"
	model "github.com/kawasima/souther-todomvc/go/internal/todomvc"
	"github.com/kawasima/souther-todomvc/go/internal/web"
)

func main() {
	addr := flag.String("addr", "localhost:8080", "the address to serve on")
	database := flag.String("db", "build/todos.db", "the SQLite database file")
	library := flag.String("library", "build/lib", "the directory bin/build.sh wrote the library into")
	schema := flag.String("schema", "../model/schema.sql", "the table the behaviors read and write")
	baseURL := flag.String("base-url", "", "what todo urls start with (default: the request's scheme and host)")
	flag.Parse()
	if err := run(*addr, *database, *library, *schema, *baseURL); err != nil {
		log.Fatal(err)
	}
}

func run(addr, database, library, schema, baseURL string) error {
	name := "libsouther.so"
	if runtime.GOOS == "darwin" {
		name = "libsouther.dylib"
	}
	lib, err := model.Load(filepath.Join(library, name))
	if err != nil {
		return err
	}
	db, err := sql.Open("sqlite", database)
	if err != nil {
		return err
	}
	defer db.Close()
	// SQLite writes one transaction at a time; one connection says so.
	db.SetMaxOpenConns(1)
	if err := store.Install(db, schema); err != nil {
		return err
	}

	server := &http.Server{
		Addr:              addr,
		Handler:           web.Router(&web.App{Library: lib, DB: db, BaseURL: baseURL}),
		ReadHeaderTimeout: 5 * time.Second,
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt)
	defer stop()
	go func() {
		<-ctx.Done()
		shutdown, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		_ = server.Shutdown(shutdown)
	}()
	log.Printf("serving todos on http://%s/todos", addr)
	if err := server.ListenAndServe(); !errors.Is(err, http.ErrServerClosed) {
		return err
	}
	return nil
}
