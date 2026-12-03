<?php

declare(strict_types=1);

namespace App;

use App\Http\BadRequest;
use App\Http\Request;
use App\Http\Response;
use App\Sqlite\SqliteDeleteAllTodos;
use App\Sqlite\SqliteFindTodo;
use App\Sqlite\SqliteReadTodos;
use App\Sqlite\SqliteRemoveTodo;
use App\Sqlite\SqliteRenameTodo;
use App\Sqlite\SqliteRepositionTodo;
use App\Sqlite\SqliteSetCompleted;
use App\Sqlite\SqliteStoreTodo;
use PDO;
use Todo\Binding;
use Todo\Example\Todomvc\Behaviors;
use Todo\Example\Todomvc\FilterCodec;
use Todo\Example\Todomvc\Position;
use Todo\Example\Todomvc\Title;
use Todo\Example\Todomvc\Todo;
use Todo\Example\Todomvc\TodoId;
use Todo\Example\Todomvc\TodoNotFound;

use function Raoh\Boundary\Json\bool_;
use function Raoh\Boundary\Json\combine;
use function Raoh\Boundary\Json\field;
use function Raoh\Boundary\Json\from_json;
use function Raoh\Boundary\Json\optional_field;

/**
 * The todo-backend API at /todos. Each request is one run of the library, so every value of the
 * model made while handling it is gone when it ends, and one SQLite transaction.
 *
 * What a title, an id and an order are is the model's: request bodies are read by the decoders the
 * binding generates for Title and Position, and nothing here checks them again.
 */
final readonly class TodoApp
{
    private function __construct(
        private Binding $binding,
        private PDO $pdo,
        private SqliteStoreTodo $storeTodo,
        private SqliteReadTodos $readTodos,
        private SqliteFindTodo $findTodo,
        private SqliteRenameTodo $renameTodo,
        private SqliteSetCompleted $setCompleted,
        private SqliteRepositionTodo $repositionTodo,
        private SqliteRemoveTodo $removeTodo,
        private SqliteDeleteAllTodos $deleteAllTodos,
    ) {
    }

    public static function create(Binding $binding, PDO $pdo): self
    {
        $pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
        $pdo->exec((string) file_get_contents(__DIR__ . '/../../model/schema.sql'));
        return new self(
            $binding,
            $pdo,
            new SqliteStoreTodo($pdo),
            new SqliteReadTodos($pdo),
            new SqliteFindTodo($pdo),
            new SqliteRenameTodo($pdo),
            new SqliteSetCompleted($pdo),
            new SqliteRepositionTodo($pdo),
            new SqliteRemoveTodo($pdo),
            new SqliteDeleteAllTodos($pdo),
        );
    }

    /** The shared library bin/build.sh wrote, whichever name the platform gives it. */
    public static function library(): string
    {
        $found = glob(__DIR__ . '/../build/lib/libsouther.*') ?: [];
        if ($found === []) {
            throw new \RuntimeException('no library under build/lib: run bin/build.sh first');
        }
        return $found[0];
    }

    public function handle(Request $request): Response
    {
        if ($request->method === 'OPTIONS') {
            return Response::noContent();
        }
        $this->pdo->beginTransaction();
        try {
            $response = $this->binding->run(fn (): Response => $this->route($request));
            $this->pdo->commit();
            return $response;
        } catch (BadRequest $bad) {
            $this->pdo->rollBack();
            return Response::badRequest($bad->issues);
        } catch (\Throwable $thrown) {
            $this->pdo->rollBack();
            throw $thrown;
        }
    }

    private function route(Request $request): Response
    {
        if ($request->path === '/todos') {
            return match ($request->method) {
                'GET' => $this->list($request),
                'POST' => $this->store($request),
                'DELETE' => $this->clear(),
                default => Response::methodNotAllowed(),
            };
        }
        if (preg_match('#^/todos/([0-9]{1,18})$#', $request->path, $m) === 1) {
            $id = TodoId::of((int) $m[1]);
            if ($id->isErr()) {
                return Response::notFound();
            }
            return match ($request->method) {
                'GET' => $this->show($request, $id->getOrThrow()),
                'PATCH' => $this->update($request, $id->getOrThrow()),
                'DELETE' => $this->delete($id->getOrThrow()),
                default => Response::methodNotAllowed(),
            };
        }
        return Response::notFound();
    }

    /**
     * Every todo. `?filter=` takes the model's Filter in its external form (`All`, `Active`,
     * `Completed`), which VisibleTodos applies; X-Remaining-Count is RemainingCount of all of them.
     * Neither is part of the todo-backend contract.
     */
    private function list(Request $request): Response
    {
        $todos = $this->readTodos->apply();
        $shown = isset($request->query['filter'])
            ? Behaviors::VisibleTodos($todos, FilterCodec::decoder()->decode($request->query['filter'])
                ->orElseThrow(BadRequest::of(...)))
            : $todos;
        return Response::ok(
            '[' . implode(',', array_map(fn (Todo $t): string => self::encode($t, $request), $shown)) . ']',
            ['X-Remaining-Count' => (string) Behaviors::RemainingCount($todos)],
        );
    }

    private function store(Request $request): Response
    {
        [$title, $order] = from_json(combine(
            field('title', Title::decoder()),
            optional_field('order', Position::decoder()),
        )->map(static fn (Title $title, ?Position $order): array => [$title, $order]))
            ->decode($request->body)
            ->orElseThrow(BadRequest::of(...));

        // The contract lets a client leave `order` out; the model has no default for Position, so
        // this is the schema's default of 0.
        $todo = $this->storeTodo->apply($title, $order ?? Position::of(0)->getOrThrow());
        return Response::created(self::encode($todo, $request));
    }

    private function clear(): Response
    {
        $this->deleteAllTodos->apply();
        return Response::noContent();
    }

    private function show(Request $request, TodoId $id): Response
    {
        $found = $this->findTodo->apply($id);
        return match ($found::class) {
            Todo::class => Response::ok(self::encode($found, $request)),
            TodoNotFound::class => Response::notFound(),
        };
    }

    private function update(Request $request, TodoId $id): Response
    {
        [$title, $completed, $order] = from_json(combine(
            optional_field('title', Title::decoder()),
            optional_field('completed', bool_()),
            optional_field('order', Position::decoder()),
        )->map(static fn (?Title $title, ?bool $completed, ?Position $order): array =>
            [$title, $completed, $order]))
            ->decode($request->body)
            ->orElseThrow(BadRequest::of(...));

        $todo = $this->findTodo->apply($id);
        if ($todo instanceof TodoNotFound) {
            return Response::notFound();
        }
        if ($title !== null) {
            $todo = $this->renameTodo->apply($todo, $title);
        }
        if ($completed !== null) {
            $todo = $this->setCompleted->apply($todo, $completed);
        }
        if ($order !== null) {
            $todo = $this->repositionTodo->apply($todo, $order);
        }
        return Response::ok(self::encode($todo, $request));
    }

    private function delete(TodoId $id): Response
    {
        $todo = $this->findTodo->apply($id);
        if ($todo instanceof TodoNotFound) {
            return Response::notFound();
        }
        $this->removeTodo->apply($todo);
        return Response::noContent();
    }

    /** The model's encoding of a todo, with the `url` the boundary mints from its id. */
    private static function encode(Todo $todo, Request $request): string
    {
        $fields = json_decode($todo->encode(), true, flags: JSON_THROW_ON_ERROR);
        $fields['url'] = $request->origin . '/todos/' . $todo->id()->value();
        return Response::json($fields);
    }
}
